import Foundation

public extension OpenAIClient {
    var responses: OpenAIResponsesEndpoint {
        OpenAIResponsesEndpoint(client: self)
    }
}

public struct OpenAIResponsesEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIResponseCreateRequest) async throws -> OpenAIResponse {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "responses", body: body)
        return try JSONDecoder().decode(OpenAIResponse.self, from: response.body)
    }
}

public struct OpenAIResponseCreateRequest: Encodable, Sendable, Equatable {
    public let model: String
    public let input: OpenAIResponseInput

    public init(model: String, input: OpenAIResponseInput) {
        self.model = model
        self.input = input
    }

    public init(model: String, input: String) {
        self.init(model: model, input: .text(input))
    }

    public init(model: String, input: [OpenAIResponseInputMessage]) {
        self.init(model: model, input: .messages(input))
    }
}

public enum OpenAIResponseInput: Encodable, Sendable, Equatable {
    case text(String)
    case messages([OpenAIResponseInputMessage])

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .text(text):
            var container = encoder.singleValueContainer()
            try container.encode(text)
        case let .messages(messages):
            var container = encoder.singleValueContainer()
            try container.encode(messages)
        }
    }
}

public struct OpenAIResponseInputMessage: Encodable, Sendable, Equatable {
    public let role: String
    public let content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

public struct OpenAIResponse: Decodable, Sendable, Equatable {
    public let id: String
    public let object: String?
    public let createdAt: Int?
    public let status: String?
    public let model: String?
    public let output: [OpenAIResponseOutputItem]?
    public let usage: OpenAIResponseUsage?
    private let decodedOutputText: String?

    public var outputText: String? {
        if let decodedOutputText {
            return decodedOutputText
        }

        let parts = output?
            .flatMap { $0.content ?? [] }
            .compactMap { content -> String? in
                guard content.type == "output_text" else {
                    return nil
                }

                return content.text
            } ?? []

        guard !parts.isEmpty else {
            return nil
        }

        return parts.joined()
    }

    public static func == (lhs: OpenAIResponse, rhs: OpenAIResponse) -> Bool {
        lhs.id == rhs.id
            && lhs.object == rhs.object
            && lhs.createdAt == rhs.createdAt
            && lhs.status == rhs.status
            && lhs.model == rhs.model
            && lhs.output == rhs.output
            && lhs.usage == rhs.usage
            && lhs.outputText == rhs.outputText
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        object = try container.decodeIfPresent(String.self, forKey: .object)
        createdAt = try container.decodeIfPresent(Int.self, forKey: .createdAt)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        output = try container.decodeIfPresent([OpenAIResponseOutputItem].self, forKey: .output)
        usage = try container.decodeIfPresent(OpenAIResponseUsage.self, forKey: .usage)
        decodedOutputText = try container.decodeIfPresent(String.self, forKey: .outputText)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case object
        case createdAt = "created_at"
        case status
        case model
        case output
        case outputText = "output_text"
        case usage
    }
}

public struct OpenAIResponseUsage: Decodable, Sendable, Equatable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let totalTokens: Int?

    public init(inputTokens: Int? = nil, outputTokens: Int? = nil, totalTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
    }

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case totalTokens = "total_tokens"
    }
}

public struct OpenAIResponseOutputItem: Decodable, Sendable, Equatable {
    public let id: String?
    public let type: String?
    public let status: String?
    public let role: String?
    public let content: [OpenAIResponseContent]?
}

public struct OpenAIResponseContent: Decodable, Sendable, Equatable {
    public let type: String?
    public let text: String?
}
