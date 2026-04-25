import Foundation

public extension OpenAIClient {
    var embeddings: OpenAIEmbeddingsEndpoint {
        OpenAIEmbeddingsEndpoint(client: self)
    }
}

public struct OpenAIEmbeddingsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIEmbeddingCreateRequest) async throws -> OpenAIEmbeddingCreateResponse {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "embeddings", body: body)
        return try JSONDecoder().decode(OpenAIEmbeddingCreateResponse.self, from: response.body)
    }
}

public struct OpenAIEmbeddingCreateRequest: Encodable, Sendable, Equatable {
    public let model: OpenAIEmbeddingModel
    public let input: OpenAIEmbeddingInput
    public let dimensions: Int64?
    public let encodingFormat: OpenAIEmbeddingEncodingFormat?
    public let user: String?

    public init(
        model: OpenAIEmbeddingModel,
        input: OpenAIEmbeddingInput,
        dimensions: Int64? = nil,
        encodingFormat: OpenAIEmbeddingEncodingFormat? = nil,
        user: String? = nil
    ) {
        self.model = model
        self.input = input
        self.dimensions = dimensions
        self.encodingFormat = encodingFormat
        self.user = user
    }

    public init(
        model: OpenAIEmbeddingModel,
        input: String,
        dimensions: Int64? = nil,
        encodingFormat: OpenAIEmbeddingEncodingFormat? = nil,
        user: String? = nil
    ) {
        self.init(
            model: model,
            input: .string(input),
            dimensions: dimensions,
            encodingFormat: encodingFormat,
            user: user
        )
    }

    public init(
        model: OpenAIEmbeddingModel,
        input: [String],
        dimensions: Int64? = nil,
        encodingFormat: OpenAIEmbeddingEncodingFormat? = nil,
        user: String? = nil
    ) {
        self.init(
            model: model,
            input: .strings(input),
            dimensions: dimensions,
            encodingFormat: encodingFormat,
            user: user
        )
    }

    public init(
        model: OpenAIEmbeddingModel,
        tokens: [Int64],
        dimensions: Int64? = nil,
        encodingFormat: OpenAIEmbeddingEncodingFormat? = nil,
        user: String? = nil
    ) {
        self.init(
            model: model,
            input: .tokens(tokens),
            dimensions: dimensions,
            encodingFormat: encodingFormat,
            user: user
        )
    }

    public init(
        model: OpenAIEmbeddingModel,
        tokenArrays: [[Int64]],
        dimensions: Int64? = nil,
        encodingFormat: OpenAIEmbeddingEncodingFormat? = nil,
        user: String? = nil
    ) {
        self.init(
            model: model,
            input: .tokenArrays(tokenArrays),
            dimensions: dimensions,
            encodingFormat: encodingFormat,
            user: user
        )
    }

    enum CodingKeys: String, CodingKey {
        case model
        case input
        case dimensions
        case encodingFormat = "encoding_format"
        case user
    }
}

public enum OpenAIEmbeddingInput: Encodable, Sendable, Equatable {
    case string(String)
    case strings([String])
    case tokens([Int64])
    case tokenArrays([[Int64]])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .strings(value):
            try container.encode(value)
        case let .tokens(value):
            try container.encode(value)
        case let .tokenArrays(value):
            try container.encode(value)
        }
    }
}

public struct OpenAIEmbeddingModel: RawRepresentable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral, Encodable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let textEmbeddingAda002 = Self(rawValue: "text-embedding-ada-002")
    public static let textEmbedding3Small = Self(rawValue: "text-embedding-3-small")
    public static let textEmbedding3Large = Self(rawValue: "text-embedding-3-large")
}

public struct OpenAIEmbeddingEncodingFormat: RawRepresentable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral, Encodable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let float = Self(rawValue: "float")
    public static let base64 = Self(rawValue: "base64")
}

public struct OpenAIEmbeddingCreateResponse: Decodable, Sendable, Equatable {
    public let data: [OpenAIEmbedding]
    public let model: String
    public let object: String?
    public let usage: OpenAIEmbeddingUsage
}

public struct OpenAIEmbedding: Decodable, Sendable, Equatable {
    public let embedding: OpenAIEmbeddingValue
    public let index: Int64
    public let object: String?
}

public enum OpenAIEmbeddingValue: Decodable, Sendable, Equatable {
    case floats([Double])
    case base64(String)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode([Double].self) {
            self = .floats(value)
            return
        }
        self = .base64(try container.decode(String.self))
    }
}

public struct OpenAIEmbeddingUsage: Decodable, Sendable, Equatable {
    public let promptTokens: Int64
    public let totalTokens: Int64

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case totalTokens = "total_tokens"
    }
}
