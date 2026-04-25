import Foundation

public extension OpenAIClient {
    var batches: OpenAIBatchesEndpoint {
        OpenAIBatchesEndpoint(client: self)
    }
}

public struct OpenAIBatchesEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIBatchCreateRequest) async throws -> OpenAIBatch {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "batches", body: body)
        return try JSONDecoder().decode(OpenAIBatch.self, from: response.body)
    }

    public func new(_ request: OpenAIBatchCreateRequest) async throws -> OpenAIBatch {
        try await create(request)
    }

    public func get(_ batchID: String) async throws -> OpenAIBatch {
        guard !batchID.isEmpty else {
            throw OpenAIBatchError.missingBatchID
        }

        let response = try await client.send(method: "GET", path: batchPath(batchID))
        return try JSONDecoder().decode(OpenAIBatch.self, from: response.body)
    }

    public func list(_ query: OpenAIBatchListRequest = .init()) async throws -> OpenAICursorPage<OpenAIBatch> {
        let response = try await client.send(method: "GET", path: openAIPath("batches", queryItems: query.queryItems))
        return try JSONDecoder().decode(OpenAICursorPage<OpenAIBatch>.self, from: response.body)
    }

    public func listAutoPaging(_ query: OpenAIBatchListRequest = .init()) -> OpenAICursorPageSequence<OpenAIBatch> {
        OpenAICursorPageSequence(initialCursor: query.after) { after in
            var nextQuery = query
            nextQuery.after = after
            return try await list(nextQuery)
        }
    }

    public func cancel(_ batchID: String) async throws -> OpenAIBatch {
        guard !batchID.isEmpty else {
            throw OpenAIBatchError.missingBatchID
        }

        let response = try await client.send(method: "POST", path: "\(batchPath(batchID))/cancel")
        return try JSONDecoder().decode(OpenAIBatch.self, from: response.body)
    }

    private func batchPath(_ batchID: String) -> String {
        "batches/\(percentEncodedOpenAIPathSegment(batchID))"
    }
}

public enum OpenAIBatchError: Error, Sendable, Equatable {
    case missingBatchID
}

public struct OpenAIBatch: Decodable, Sendable, Equatable, OpenAIIdentifiablePageItem {
    public let id: String
    public let object: String?
    public let cancelledAt: Int64?
    public let cancellingAt: Int64?
    public let completedAt: Int64?
    public let completionWindow: OpenAIBatchCompletionWindow?
    public let createdAt: Int64?
    public let endpoint: OpenAIBatchEndpoint?
    public let errorFileID: String?
    public let errors: OpenAIBatchErrors?
    public let expiredAt: Int64?
    public let expiresAt: Int64?
    public let failedAt: Int64?
    public let finalizingAt: Int64?
    public let inProgressAt: Int64?
    public let inputFileID: String?
    public let metadata: [String: String]?
    public let model: String?
    public let outputFileID: String?
    public let requestCounts: OpenAIBatchRequestCounts?
    public let status: OpenAIBatchStatus?
    public let usage: OpenAIBatchUsage?

    private enum CodingKeys: String, CodingKey {
        case id
        case object
        case cancelledAt = "cancelled_at"
        case cancellingAt = "cancelling_at"
        case completedAt = "completed_at"
        case completionWindow = "completion_window"
        case createdAt = "created_at"
        case endpoint
        case errorFileID = "error_file_id"
        case errors
        case expiredAt = "expired_at"
        case expiresAt = "expires_at"
        case failedAt = "failed_at"
        case finalizingAt = "finalizing_at"
        case inProgressAt = "in_progress_at"
        case inputFileID = "input_file_id"
        case metadata
        case model
        case outputFileID = "output_file_id"
        case requestCounts = "request_counts"
        case status
        case usage
    }
}

public struct OpenAIBatchErrors: Decodable, Sendable, Equatable {
    public let data: [OpenAIBatchErrorObject]?
    public let object: String?
}

public struct OpenAIBatchErrorObject: Decodable, Sendable, Equatable {
    public let code: String?
    public let line: Int64?
    public let message: String?
    public let param: String?
}

public struct OpenAIBatchRequestCounts: Decodable, Sendable, Equatable {
    public let completed: Int64?
    public let failed: Int64?
    public let total: Int64?
}

public struct OpenAIBatchUsage: Decodable, Sendable, Equatable {
    public let inputTokens: Int64?
    public let inputTokensDetails: OpenAIBatchUsageInputTokensDetails?
    public let outputTokens: Int64?
    public let outputTokensDetails: OpenAIBatchUsageOutputTokensDetails?
    public let totalTokens: Int64?

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case inputTokensDetails = "input_tokens_details"
        case outputTokens = "output_tokens"
        case outputTokensDetails = "output_tokens_details"
        case totalTokens = "total_tokens"
    }
}

public struct OpenAIBatchUsageInputTokensDetails: Decodable, Sendable, Equatable {
    public let cachedTokens: Int64?

    private enum CodingKeys: String, CodingKey {
        case cachedTokens = "cached_tokens"
    }
}

public struct OpenAIBatchUsageOutputTokensDetails: Decodable, Sendable, Equatable {
    public let reasoningTokens: Int64?

    private enum CodingKeys: String, CodingKey {
        case reasoningTokens = "reasoning_tokens"
    }
}

public struct OpenAIBatchStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let validating = Self(rawValue: "validating")
    public static let failed = Self(rawValue: "failed")
    public static let inProgress = Self(rawValue: "in_progress")
    public static let finalizing = Self(rawValue: "finalizing")
    public static let completed = Self(rawValue: "completed")
    public static let expired = Self(rawValue: "expired")
    public static let cancelling = Self(rawValue: "cancelling")
    public static let cancelled = Self(rawValue: "cancelled")
}

public struct OpenAIBatchEndpoint: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let responses = Self(rawValue: "/v1/responses")
    public static let chatCompletions = Self(rawValue: "/v1/chat/completions")
    public static let embeddings = Self(rawValue: "/v1/embeddings")
    public static let completions = Self(rawValue: "/v1/completions")
    public static let moderations = Self(rawValue: "/v1/moderations")
    public static let imageGenerations = Self(rawValue: "/v1/images/generations")
    public static let imageEdits = Self(rawValue: "/v1/images/edits")
    public static let videos = Self(rawValue: "/v1/videos")
}

public struct OpenAIBatchCompletionWindow: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let hours24 = Self(rawValue: "24h")
}

public struct OpenAIBatchCreateRequest: Encodable, Sendable, Equatable {
    public let inputFileID: String
    public let endpoint: OpenAIBatchEndpoint
    public let completionWindow: OpenAIBatchCompletionWindow
    public let metadata: [String: String]?
    public let outputExpiresAfter: OpenAIBatchOutputExpiresAfter?

    public init(
        inputFileID: String,
        endpoint: OpenAIBatchEndpoint,
        completionWindow: OpenAIBatchCompletionWindow = .hours24,
        metadata: [String: String]? = nil,
        outputExpiresAfter: OpenAIBatchOutputExpiresAfter? = nil
    ) {
        self.inputFileID = inputFileID
        self.endpoint = endpoint
        self.completionWindow = completionWindow
        self.metadata = metadata
        self.outputExpiresAfter = outputExpiresAfter
    }

    private enum CodingKeys: String, CodingKey {
        case inputFileID = "input_file_id"
        case endpoint
        case completionWindow = "completion_window"
        case metadata
        case outputExpiresAfter = "output_expires_after"
    }
}

public struct OpenAIBatchOutputExpiresAfter: Encodable, Sendable, Equatable {
    public let seconds: Int64
    public let anchor: String

    public init(seconds: Int64, anchor: String = "created_at") {
        self.seconds = seconds
        self.anchor = anchor
    }
}

public struct OpenAIBatchListRequest: Sendable, Equatable {
    public var after: String?
    public var limit: Int64?

    public init(after: String? = nil, limit: Int64? = nil) {
        self.after = after
        self.limit = limit
    }

    internal var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []

        if let after {
            items.append(URLQueryItem(name: "after", value: after))
        }

        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }

        return items
    }
}
