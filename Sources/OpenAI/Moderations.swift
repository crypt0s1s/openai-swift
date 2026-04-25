import Foundation

public extension OpenAIClient {
    var moderations: OpenAIModerationsEndpoint {
        OpenAIModerationsEndpoint(client: self)
    }
}

public struct OpenAIModerationsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIModerationCreateRequest) async throws -> OpenAIModerationCreateResponse {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "moderations", body: body)
        return try JSONDecoder().decode(OpenAIModerationCreateResponse.self, from: response.body)
    }
}

public struct OpenAIModerationCreateRequest: Encodable, Sendable, Equatable {
    public let input: OpenAIModerationInput
    public let model: OpenAIModerationModel?

    public init(input: OpenAIModerationInput, model: OpenAIModerationModel? = nil) {
        self.input = input
        self.model = model
    }

    public init(input: String, model: OpenAIModerationModel? = nil) {
        self.init(input: .string(input), model: model)
    }

    public init(input: [String], model: OpenAIModerationModel? = nil) {
        self.init(input: .strings(input), model: model)
    }

    public init(input: [OpenAIModerationInputItem], model: OpenAIModerationModel? = nil) {
        self.init(input: .multimodal(input), model: model)
    }
}

public enum OpenAIModerationInput: Encodable, Sendable, Equatable {
    case string(String)
    case strings([String])
    case multimodal([OpenAIModerationInputItem])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .strings(value):
            try container.encode(value)
        case let .multimodal(value):
            try container.encode(value)
        }
    }
}

public enum OpenAIModerationInputItem: Encodable, Sendable, Equatable {
    case text(String)
    case imageURL(String)

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .text(text):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case let .imageURL(url):
            try container.encode("image_url", forKey: .type)
            try container.encode(OpenAIModerationImageURL(url: url), forKey: .imageURL)
        }
    }

    enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }
}

public struct OpenAIModerationImageURL: Encodable, Sendable, Equatable {
    public let url: String

    public init(url: String) {
        self.url = url
    }
}

public struct OpenAIModerationModel: RawRepresentable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral, Encodable {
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

    public static let omniModerationLatest = Self(rawValue: "omni-moderation-latest")
    public static let omniModeration20240926 = Self(rawValue: "omni-moderation-2024-09-26")
    public static let textModerationLatest = Self(rawValue: "text-moderation-latest")
    public static let textModerationStable = Self(rawValue: "text-moderation-stable")
}

public struct OpenAIModerationCreateResponse: Decodable, Sendable, Equatable {
    public let id: String
    public let model: String
    public let results: [OpenAIModerationResult]
}

public struct OpenAIModerationResult: Decodable, Sendable, Equatable {
    public let flagged: Bool
    public let categories: OpenAIModerationCategories
    public let categoryScores: OpenAIModerationCategoryScores
    public let categoryAppliedInputTypes: OpenAIModerationCategoryAppliedInputTypes

    enum CodingKeys: String, CodingKey {
        case flagged
        case categories
        case categoryScores = "category_scores"
        case categoryAppliedInputTypes = "category_applied_input_types"
    }
}

public struct OpenAIModerationCategories: Decodable, Sendable, Equatable {
    public let harassment: Bool
    public let harassmentThreatening: Bool
    public let hate: Bool
    public let hateThreatening: Bool
    public let illicit: Bool
    public let illicitViolent: Bool
    public let selfHarm: Bool
    public let selfHarmInstructions: Bool
    public let selfHarmIntent: Bool
    public let sexual: Bool
    public let sexualMinors: Bool
    public let violence: Bool
    public let violenceGraphic: Bool

    enum CodingKeys: String, CodingKey {
        case harassment
        case harassmentThreatening = "harassment/threatening"
        case hate
        case hateThreatening = "hate/threatening"
        case illicit
        case illicitViolent = "illicit/violent"
        case selfHarm = "self-harm"
        case selfHarmInstructions = "self-harm/instructions"
        case selfHarmIntent = "self-harm/intent"
        case sexual
        case sexualMinors = "sexual/minors"
        case violence
        case violenceGraphic = "violence/graphic"
    }
}

public struct OpenAIModerationCategoryScores: Decodable, Sendable, Equatable {
    public let harassment: Double
    public let harassmentThreatening: Double
    public let hate: Double
    public let hateThreatening: Double
    public let illicit: Double
    public let illicitViolent: Double
    public let selfHarm: Double
    public let selfHarmInstructions: Double
    public let selfHarmIntent: Double
    public let sexual: Double
    public let sexualMinors: Double
    public let violence: Double
    public let violenceGraphic: Double

    enum CodingKeys: String, CodingKey {
        case harassment
        case harassmentThreatening = "harassment/threatening"
        case hate
        case hateThreatening = "hate/threatening"
        case illicit
        case illicitViolent = "illicit/violent"
        case selfHarm = "self-harm"
        case selfHarmInstructions = "self-harm/instructions"
        case selfHarmIntent = "self-harm/intent"
        case sexual
        case sexualMinors = "sexual/minors"
        case violence
        case violenceGraphic = "violence/graphic"
    }
}

public struct OpenAIModerationCategoryAppliedInputTypes: Decodable, Sendable, Equatable {
    public let harassment: [String]
    public let harassmentThreatening: [String]
    public let hate: [String]
    public let hateThreatening: [String]
    public let illicit: [String]
    public let illicitViolent: [String]
    public let selfHarm: [String]
    public let selfHarmInstructions: [String]
    public let selfHarmIntent: [String]
    public let sexual: [String]
    public let sexualMinors: [String]
    public let violence: [String]
    public let violenceGraphic: [String]

    enum CodingKeys: String, CodingKey {
        case harassment
        case harassmentThreatening = "harassment/threatening"
        case hate
        case hateThreatening = "hate/threatening"
        case illicit
        case illicitViolent = "illicit/violent"
        case selfHarm = "self-harm"
        case selfHarmInstructions = "self-harm/instructions"
        case selfHarmIntent = "self-harm/intent"
        case sexual
        case sexualMinors = "sexual/minors"
        case violence
        case violenceGraphic = "violence/graphic"
    }
}
