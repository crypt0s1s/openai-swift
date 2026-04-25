import Foundation

public struct OpenAIConfiguration: Sendable, Equatable {
    public static let defaultBaseURL = URL(string: "https://api.openai.com/v1/")!

    public let apiKey: String
    public let baseURL: URL
    public let organization: String?
    public let project: String?
    public let maxRetries: Int
    public let requestTimeout: TimeInterval?

    public init(
        apiKey: String,
        baseURL: URL = OpenAIConfiguration.defaultBaseURL,
        organization: String? = nil,
        project: String? = nil,
        maxRetries: Int = 2,
        requestTimeout: TimeInterval? = nil
    ) {
        precondition(maxRetries >= 0, "maxRetries must be non-negative")

        self.apiKey = apiKey
        self.baseURL = Self.normalizedBaseURL(baseURL)
        self.organization = organization
        self.project = project
        self.maxRetries = maxRetries
        self.requestTimeout = requestTimeout
    }

    private static func normalizedBaseURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        if components.percentEncodedPath.isEmpty {
            components.percentEncodedPath = "/"
        } else if !components.percentEncodedPath.hasSuffix("/") {
            components.percentEncodedPath += "/"
        }

        return components.url ?? url
    }
}
