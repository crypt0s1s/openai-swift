import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class URLSessionOpenAITransport: OpenAITransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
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
            continuation.finish(throwing: OpenAITransportError.streamingUnsupported)
        }
    }
}
