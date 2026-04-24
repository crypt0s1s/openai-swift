import Foundation

public struct OpenAIClient: Sendable {
    public let configuration: OpenAIConfiguration
    internal let transport: any OpenAITransport

    public init(
        apiKey: String,
        baseURL: URL = OpenAIConfiguration.defaultBaseURL,
        organization: String? = nil,
        project: String? = nil,
        transport: any OpenAITransport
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

    public init(configuration: OpenAIConfiguration, transport: any OpenAITransport) {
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
        body: Data? = nil
    ) async throws -> OpenAIHTTPResponse {
        guard !configuration.apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        let request = OpenAIHTTPRequest(
            method: method,
            url: makeURL(path: path),
            headers: makeHeaders(callerHeaders: headers, body: body),
            body: body
        )
        let response = try await transport.send(request)

        guard 200..<300 ~= response.statusCode else {
            throw OpenAIAPIStatusError.make(from: response)
        }

        return response
    }

    private func makeURL(path: String) -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            return configuration.baseURL
        }

        let basePath = components.percentEncodedPath
        let pathAndQuery = splitPathAndQuery(path)
        components.percentEncodedPath = join(basePath: basePath, requestPath: pathAndQuery.path)
        components.percentEncodedQuery = join(baseQuery: components.percentEncodedQuery, requestQuery: pathAndQuery.query)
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
        case let (base?, request?) where !base.isEmpty && !request.isEmpty:
            return base + "&" + request
        case let (base?, _) where !base.isEmpty:
            return base
        case let (_, request?) where !request.isEmpty:
            return request
        default:
            return nil
        }
    }

    private func makeHeaders(callerHeaders: [String: String], body: Data?) -> [String: String] {
        let managedHeaders = [
            "authorization",
            "openai-organization",
            "openai-project",
            "accept",
            "content-type",
        ]
        var headers = callerHeaders.filter { name, _ in
            !managedHeaders.contains(asciiLowercase(name))
        }

        headers["Authorization"] = "Bearer \(configuration.apiKey)"
        headers["Accept"] = "application/json"

        if let organization = configuration.organization {
            headers["OpenAI-Organization"] = organization
        }

        if let project = configuration.project {
            headers["OpenAI-Project"] = project
        }

        if body != nil {
            headers["Content-Type"] = "application/json"
        }

        return headers
    }

    private func asciiLowercase(_ string: String) -> String {
        String(string.utf8.map { byte in
            if byte >= 65 && byte <= 90 {
                return Character(UnicodeScalar(byte + 32))
            }

            return Character(UnicodeScalar(byte))
        })
    }
}
