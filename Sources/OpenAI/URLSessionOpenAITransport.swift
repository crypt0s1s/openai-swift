import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class URLSessionOpenAITransport: OpenAITransport, @unchecked Sendable {
    private let session: URLSession
    private let sessionConfiguration: URLSessionConfiguration

    public init(session: URLSession = .shared) {
        self.session = session
        sessionConfiguration = session.configuration
    }

    public func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        if let timeout = request.timeout, timeout > 0 {
            urlRequest.timeoutInterval = timeout
        }

        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let body: Data
        let urlResponse: URLResponse
        do {
            (body, urlResponse) = try await session.data(for: urlRequest)
        } catch let error as URLError where error.code == .timedOut {
            throw OpenAITransportError.requestTimedOut
        }

        guard let httpResponse = urlResponse as? HTTPURLResponse else {
            throw OpenAITransportError.invalidResponse
        }

        var headers: [String: String] = [:]
        for (name, value) in httpResponse.allHeaderFields {
            headers[String(describing: name)] = String(describing: value)
        }

        return OpenAIHTTPResponse(
            statusCode: httpResponse.statusCode,
            headers: headers,
            body: body
        )
    }

    public func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let delegate = StreamingDelegate(continuation: continuation)
            let session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: nil)
            delegate.session = session

            var urlRequest = URLRequest(url: request.url)
            urlRequest.httpMethod = request.method
            urlRequest.httpBody = request.body
            if let timeout = request.timeout, timeout > 0 {
                urlRequest.timeoutInterval = timeout
            }

            for (name, value) in request.headers {
                urlRequest.setValue(value, forHTTPHeaderField: name)
            }

            let task = session.dataTask(with: urlRequest)
            continuation.onTermination = { _ in
                task.cancel()
                session.invalidateAndCancel()
            }
            task.resume()
        }
    }
}

private final class StreamingDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let continuation: AsyncThrowingStream<OpenAIStreamChunk, Error>.Continuation
    private var parser = OpenAISSEParser()
    private var statusCode: Int?
    private var headers: [String: String] = [:]
    private var errorBody = Data()
    private var didFinish = false

    fileprivate weak var session: URLSession?

    init(continuation: AsyncThrowingStream<OpenAIStreamChunk, Error>.Continuation) {
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse else {
            finish(throwing: OpenAITransportError.invalidResponse)
            completionHandler(.cancel)
            return
        }

        lock.withLock {
            statusCode = httpResponse.statusCode
            headers = Dictionary(uniqueKeysWithValues: httpResponse.allHeaderFields.map {
                (String(describing: $0.key), String(describing: $0.value))
            })
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let isSuccess = lock.withLock {
            statusCode.map { 200..<300 ~= $0 } ?? false
        }

        guard isSuccess else {
            lock.withLock {
                errorBody.append(data)
            }
            return
        }

        do {
            let chunks = try lock.withLock {
                try parser.append(data)
            }
            for chunk in chunks {
                continuation.yield(chunk)
            }
        } catch {
            finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            if let urlError = error as? URLError, urlError.code == .timedOut {
                finish(throwing: OpenAITransportError.requestTimedOut)
            } else if let urlError = error as? URLError, urlError.code == .cancelled {
                finish()
            } else {
                finish(throwing: error)
            }
            return
        }

        let status = lock.withLock { statusCode }
        guard let status else {
            finish(throwing: OpenAITransportError.invalidResponse)
            return
        }

        guard 200..<300 ~= status else {
            let response = lock.withLock {
                OpenAIHTTPResponse(statusCode: status, headers: headers, body: errorBody)
            }
            finish(throwing: OpenAIAPIStatusError.make(from: response))
            return
        }

        do {
            let chunks = try lock.withLock {
                try parser.finish()
            }
            for chunk in chunks {
                continuation.yield(chunk)
            }
            finish()
        } catch {
            finish(throwing: error)
        }
    }

    private func finish(throwing error: Error? = nil) {
        let shouldFinish = lock.withLock { () -> Bool in
            guard !didFinish else {
                return false
            }
            didFinish = true
            return true
        }

        guard shouldFinish else {
            return
        }

        continuation.finish(throwing: error)
        session?.finishTasksAndInvalidate()
    }
}
