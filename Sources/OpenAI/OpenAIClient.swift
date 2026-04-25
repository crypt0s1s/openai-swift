import Foundation

public struct OpenAIClient: Sendable {
    public let configuration: OpenAIConfiguration
    internal let transport: any OpenAITransport

    public init(
        apiKey: String,
        baseURL: URL = OpenAIConfiguration.defaultBaseURL,
        organization: String? = nil,
        project: String? = nil,
        transport: any OpenAITransport = URLSessionOpenAITransport()
    ) {
        self.init(
            configuration: OpenAIConfiguration(
                apiKey: apiKey,
                baseURL: baseURL,
                organization: organization,
                project: project
            ),
            transport: transport
        )
    }

    public init(
        configuration: OpenAIConfiguration,
        transport: any OpenAITransport = URLSessionOpenAITransport()
    ) {
        self.configuration = configuration
        self.transport = transport
    }

    internal enum OpenAIClientError: Error, Sendable, Equatable {
        case missingAPIKey
    }

    internal func send(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: Data? = nil,
        contentType: String? = nil,
        accept: String = "application/json"
    ) async throws -> OpenAIHTTPResponse {
        guard !configuration.apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        let url = makeURL(path: path)
        var attempt = 0

        while true {
            let request = OpenAIHTTPRequest(
                method: method,
                url: url,
                headers: makeHeaders(
                    callerHeaders: headers,
                    body: body,
                    contentType: contentType,
                    attempt: attempt,
                    accept: accept
                ),
                body: body,
                timeout: requestTimeout
            )

            let response: OpenAIHTTPResponse
            do {
                response = try await transport.send(request)
            } catch {
                guard attempt < configuration.maxRetries, shouldRetry(error: error) else {
                    throw error
                }

                try await sleepBeforeRetry(attempt: attempt, response: nil)
                attempt += 1
                continue
            }

            guard 200..<300 ~= response.statusCode else {
                guard attempt < configuration.maxRetries, shouldRetry(response: response) else {
                    throw OpenAIAPIStatusError.make(from: response)
                }

                try await sleepBeforeRetry(attempt: attempt, response: response)
                attempt += 1
                continue
            }

            return response
        }
    }

    internal func stream(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: Data? = nil
    ) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
        AsyncThrowingStream { continuation in
            guard !configuration.apiKey.isEmpty else {
                continuation.finish(throwing: OpenAIClientError.missingAPIKey)
                return
            }

            let request = OpenAIHTTPRequest(
                method: method,
                url: makeURL(path: path),
                headers: makeHeaders(
                    callerHeaders: headers,
                    body: body,
                    attempt: 0,
                    accept: "text/event-stream"
                ),
                body: body,
                timeout: requestTimeout
            )

            let task = Task {
                do {
                    for try await chunk in transport.stream(request) {
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func makeURL(path: String) -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)
        else {
            return configuration.baseURL
        }

        let basePath = components.percentEncodedPath
        let pathAndQuery = splitPathAndQuery(path)
        components.percentEncodedPath = join(basePath: basePath, requestPath: pathAndQuery.path)
        components.percentEncodedQuery = join(
            baseQuery: components.percentEncodedQuery,
            requestQuery: pathAndQuery.query
        )
        components.fragment = nil
        components.percentEncodedFragment = nil

        return components.url ?? configuration.baseURL
    }

    private func splitPathAndQuery(_ path: String) -> (path: String, query: String?) {
        guard let questionMark = path.firstIndex(of: "?") else {
            return (path, nil)
        }

        let pathPart = String(path[..<questionMark])
        let queryStart = path.index(after: questionMark)
        return (pathPart, String(path[queryStart...]))
    }

    private func join(basePath: String, requestPath: String) -> String {
        let normalizedBase = basePath.isEmpty ? "/" : basePath
        let trimmedRequestPath = requestPath.drop { $0 == "/" }

        guard !trimmedRequestPath.isEmpty else {
            return normalizedBase
        }

        if normalizedBase.hasSuffix("/") {
            return normalizedBase + trimmedRequestPath
        }

        return normalizedBase + "/" + trimmedRequestPath
    }

    private func join(baseQuery: String?, requestQuery: String?) -> String? {
        switch (baseQuery, requestQuery) {
        case (let base?, let request?) where !base.isEmpty && !request.isEmpty:
            return base + "&" + request
        case (let base?, _) where !base.isEmpty:
            return base
        case (_, let request?) where !request.isEmpty:
            return request
        default:
            return nil
        }
    }

    private func makeHeaders(
        callerHeaders: [String: String],
        body: Data?,
        contentType: String? = nil,
        attempt: Int,
        accept: String = "application/json"
    ) -> [String: String] {
        let managedHeaders = [
            "authorization",
            "openai-organization",
            "openai-project",
            "accept",
            "content-type",
            "user-agent",
            "x-stainless-lang",
            "x-stainless-package-version",
            "x-stainless-os",
            "x-stainless-arch",
            "x-stainless-runtime",
            "x-stainless-runtime-version",
            "x-stainless-retry-count",
            "x-stainless-timeout",
        ]
        var headers = callerHeaders.filter { name, _ in
            !managedHeaders.contains(asciiLowercase(name))
        }

        headers["Authorization"] = "Bearer \(configuration.apiKey)"
        headers["Accept"] = accept
        headers["User-Agent"] = "OpenAI/Swift 0.1.0"
        headers["X-Stainless-Lang"] = "swift"
        headers["X-Stainless-Package-Version"] = "0.1.0"
        headers["X-Stainless-OS"] = Self.stainlessOS
        headers["X-Stainless-Arch"] = Self.stainlessArch
        headers["X-Stainless-Runtime"] = "swift"
        headers["X-Stainless-Runtime-Version"] = Self.stainlessRuntimeVersion
        headers["X-Stainless-Retry-Count"] = String(attempt)

        if let organization = configuration.organization {
            headers["OpenAI-Organization"] = organization
        }

        if let project = configuration.project {
            headers["OpenAI-Project"] = project
        }

        if body != nil {
            headers["Content-Type"] = contentType ?? "application/json"
        }

        if let requestTimeout = configuration.requestTimeout, requestTimeout > 0 {
            headers["X-Stainless-Timeout"] = String(Int(requestTimeout))
        }

        return headers
    }

    private func shouldRetry(error: Error) -> Bool {
        if error is CancellationError {
            return false
        }

        if let transportError = error as? OpenAITransportError, transportError == .requestTimedOut {
            return false
        }

        if let urlError = error as? URLError {
            return urlError.code != .cancelled && urlError.code != .timedOut
        }

        return true
    }

    private func shouldRetry(response: OpenAIHTTPResponse) -> Bool {
        if let shouldRetry = headerValue("x-should-retry", in: response.headers) {
            return shouldRetry == "true"
        }

        return response.statusCode == 408 || response.statusCode == 409 || response.statusCode == 429
            || response.statusCode >= 500
    }

    private func sleepBeforeRetry(attempt: Int, response: OpenAIHTTPResponse?) async throws {
        let delay = retryDelay(from: response) ?? fallbackRetryDelay(attempt: attempt)
        guard delay > 0 else {
            return
        }

        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
    }

    private func retryDelay(from response: OpenAIHTTPResponse?) -> TimeInterval? {
        guard let response else {
            return nil
        }

        if let retryAfterMS = headerValue("retry-after-ms", in: response.headers),
            let milliseconds = TimeInterval(retryAfterMS)
        {
            return max(0, milliseconds / 1_000)
        }

        if let retryAfter = headerValue("retry-after", in: response.headers) {
            if let seconds = TimeInterval(retryAfter) {
                return max(0, seconds)
            }

            if let date = Self.makeHTTPDateFormatter().date(from: retryAfter) {
                return max(0, date.timeIntervalSinceNow)
            }
        }

        return nil
    }

    private func fallbackRetryDelay(attempt: Int) -> TimeInterval {
        let baseDelay = min(8, 0.5 * pow(2, Double(attempt)))
        let jitter = Double.random(in: 0...(baseDelay * 0.25))
        return baseDelay - jitter
    }

    private static var stainlessOS: String {
        #if os(macOS)
            "MacOS"
        #elseif os(iOS)
            "iOS"
        #elseif os(tvOS)
            "tvOS"
        #elseif os(watchOS)
            "watchOS"
        #elseif os(Linux)
            "Linux"
        #elseif os(Windows)
            "Windows"
        #else
            "Other:Unknown"
        #endif
    }

    private static var stainlessArch: String {
        #if arch(arm64)
            "arm64"
        #elseif arch(x86_64)
            "x64"
        #elseif arch(arm)
            "arm"
        #elseif arch(i386)
            "x32"
        #else
            "other:unknown"
        #endif
    }

    private static var stainlessRuntimeVersion: String {
        #if compiler(>=6.0)
            "6.0"
        #elseif compiler(>=5.10)
            "5.10"
        #elseif compiler(>=5.9)
            "5.9"
        #else
            "unknown"
        #endif
    }

    private func headerValue(_ header: String, in headers: [String: String]) -> String? {
        for (name, value) in headers where asciiLowercase(name) == header {
            return value
        }

        return nil
    }

    private var requestTimeout: TimeInterval? {
        guard let timeout = configuration.requestTimeout, timeout > 0 else {
            return nil
        }

        return timeout
    }

    private static func makeHTTPDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter
    }

    private func asciiLowercase(_ string: String) -> String {
        String(
            string.utf8.map { byte in
                if byte >= 65 && byte <= 90 {
                    return Character(UnicodeScalar(byte + 32))
                }

                return Character(UnicodeScalar(byte))
            })
    }
}
