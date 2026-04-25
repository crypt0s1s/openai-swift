import Foundation

public extension OpenAIClient {
    var chatCompletions: OpenAIChatCompletionsEndpoint {
        OpenAIChatCompletionsEndpoint(client: self)
    }
}

public struct OpenAIChatCompletionsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public var messages: OpenAIChatCompletionMessagesEndpoint {
        OpenAIChatCompletionMessagesEndpoint(client: client)
    }

    public func create(_ request: OpenAIChatCompletionCreateRequest) async throws -> OpenAIChatCompletion {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "chat/completions", body: body)
        return try JSONDecoder().decode(OpenAIChatCompletion.self, from: response.body)
    }

    public func createStreaming(
        _ request: OpenAIChatCompletionCreateRequest
    ) -> AsyncThrowingStream<OpenAIChatCompletionChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let body = try JSONEncoder().encode(OpenAIChatCompletionCreateStreamingRequest(request: request))
                    var didReceiveDone = false
                    for try await chunk in client.stream(method: "POST", path: "chat/completions", body: body) {
                        guard !didReceiveDone else {
                            continue
                        }
                        if String(decoding: chunk.data, as: UTF8.self).hasPrefix("[DONE]") {
                            didReceiveDone = true
                            continue
                        }
                        if let streamError = OpenAIChatCompletionStreamError(data: chunk.data) {
                            throw streamError
                        }
                        let decoded = try JSONDecoder().decode(OpenAIChatCompletionChunk.self, from: chunk.data)
                        continuation.yield(decoded)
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

    public func get(_ completionID: String) async throws -> OpenAIChatCompletion {
        guard !completionID.isEmpty else {
            throw OpenAIChatCompletionError.missingCompletionID
        }

        let response = try await client.send(
            method: "GET",
            path: chatCompletionBasePath(completionID)
        )
        return try JSONDecoder().decode(OpenAIChatCompletion.self, from: response.body)
    }

    public func update(
        _ completionID: String,
        _ request: OpenAIChatCompletionUpdateRequest
    ) async throws -> OpenAIChatCompletion {
        guard !completionID.isEmpty else {
            throw OpenAIChatCompletionError.missingCompletionID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(
            method: "POST",
            path: chatCompletionBasePath(completionID),
            body: body
        )
        return try JSONDecoder().decode(OpenAIChatCompletion.self, from: response.body)
    }

    public func list(
        _ query: OpenAIChatCompletionListRequest = OpenAIChatCompletionListRequest()
    ) async throws -> OpenAIChatCompletionList {
        let response = try await client.send(
            method: "GET",
            path: chatCompletionListPath(query)
        )
        return try JSONDecoder().decode(OpenAIChatCompletionList.self, from: response.body)
    }

    public func delete(_ completionID: String) async throws -> OpenAIChatCompletionDeleted {
        guard !completionID.isEmpty else {
            throw OpenAIChatCompletionError.missingCompletionID
        }

        let response = try await client.send(
            method: "DELETE",
            path: chatCompletionBasePath(completionID)
        )
        return try JSONDecoder().decode(OpenAIChatCompletionDeleted.self, from: response.body)
    }

    private func chatCompletionListPath(_ query: OpenAIChatCompletionListRequest) -> String {
        guard !query.queryItems.isEmpty else {
            return "chat/completions"
        }

        var components = URLComponents()
        components.queryItems = query.queryItems
        let query = components.percentEncodedQuery ?? ""
        return "chat/completions?\(query)"
    }

    private func chatCompletionBasePath(_ completionID: String) -> String {
        "chat/completions/\(percentEncodedOpenAIPathSegment(completionID))"
    }
}

public struct OpenAIChatCompletionMessagesEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func list(
        _ completionID: String,
        query: OpenAIChatCompletionMessageListRequest = OpenAIChatCompletionMessageListRequest()
    ) async throws -> OpenAIChatCompletionMessageList {
        guard !completionID.isEmpty else {
            throw OpenAIChatCompletionError.missingCompletionID
        }

        let response = try await client.send(
            method: "GET",
            path: chatCompletionMessagesPath(completionID, query: query)
        )
        return try JSONDecoder().decode(OpenAIChatCompletionMessageList.self, from: response.body)
    }

    private func chatCompletionMessagesPath(
        _ completionID: String,
        query: OpenAIChatCompletionMessageListRequest
    ) -> String {
        let basePath = "chat/completions/\(percentEncodedOpenAIPathSegment(completionID))/messages"
        guard !query.queryItems.isEmpty else {
            return basePath
        }

        var components = URLComponents()
        components.queryItems = query.queryItems
        let query = components.percentEncodedQuery ?? ""
        return "\(basePath)?\(query)"
    }
}

public enum OpenAIChatCompletionError: Error, Sendable, Equatable {
    case missingCompletionID
}

private struct OpenAIChatCompletionCreateStreamingRequest: Encodable {
    let model: OpenAIChatCompletionModel
    let messages: [OpenAIChatCompletionMessage]
    let maxTokens: Int64?
    let maxCompletionTokens: Int64?
    let temperature: Double?
    let stream = true

    init(request: OpenAIChatCompletionCreateRequest) {
        model = request.model
        messages = request.messages
        maxTokens = request.maxTokens
        maxCompletionTokens = request.maxCompletionTokens
        temperature = request.temperature
    }

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case maxTokens = "max_tokens"
        case maxCompletionTokens = "max_completion_tokens"
        case temperature
        case stream
    }
}

public struct OpenAIChatCompletionCreateRequest: Encodable, Sendable, Equatable {
    public let model: OpenAIChatCompletionModel
    public let messages: [OpenAIChatCompletionMessage]
    public let maxTokens: Int64?
    public let maxCompletionTokens: Int64?
    public let temperature: Double?

    public init(
        model: OpenAIChatCompletionModel,
        messages: [OpenAIChatCompletionMessage],
        maxTokens: Int64? = nil,
        maxCompletionTokens: Int64? = nil,
        temperature: Double? = nil
    ) {
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
        self.maxCompletionTokens = maxCompletionTokens
        self.temperature = temperature
    }

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case maxTokens = "max_tokens"
        case maxCompletionTokens = "max_completion_tokens"
        case temperature
    }
}

public struct OpenAIChatCompletionUpdateRequest: Encodable, Sendable, Equatable {
    public let metadata: [String: String]

    public init(metadata: [String: String]) {
        self.metadata = metadata
    }
}

public struct OpenAIChatCompletionListRequest: Sendable, Equatable {
    public let after: String?
    public let limit: Int64?
    public let model: String?
    public let metadata: [String: String]
    public let order: OpenAIChatCompletionListOrder?

    public init(
        after: String? = nil,
        limit: Int64? = nil,
        model: String? = nil,
        metadata: [String: String] = [:],
        order: OpenAIChatCompletionListOrder? = nil
    ) {
        self.after = after
        self.limit = limit
        self.model = model
        self.metadata = metadata
        self.order = order
    }

    internal var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []

        if let after {
            items.append(URLQueryItem(name: "after", value: after))
        }

        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }

        if let model {
            items.append(URLQueryItem(name: "model", value: model))
        }

        for key in metadata.keys.sorted() {
            items.append(URLQueryItem(name: "metadata[\(key)]", value: metadata[key]))
        }

        if let order {
            items.append(URLQueryItem(name: "order", value: order.rawValue))
        }

        return items
    }
}

public struct OpenAIChatCompletionMessageListRequest: Sendable, Equatable {
    public let after: String?
    public let limit: Int64?
    public let order: OpenAIChatCompletionMessageListOrder?

    public init(
        after: String? = nil,
        limit: Int64? = nil,
        order: OpenAIChatCompletionMessageListOrder? = nil
    ) {
        self.after = after
        self.limit = limit
        self.order = order
    }

    internal var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []

        if let after {
            items.append(URLQueryItem(name: "after", value: after))
        }

        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }

        if let order {
            items.append(URLQueryItem(name: "order", value: order.rawValue))
        }

        return items
    }
}

public struct OpenAIChatCompletionListOrder: RawRepresentable, Sendable, Equatable, Hashable,
    ExpressibleByStringLiteral
{
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public static let asc = Self(rawValue: "asc")
    public static let desc = Self(rawValue: "desc")
}

public struct OpenAIChatCompletionMessageListOrder: RawRepresentable, Sendable, Equatable, Hashable,
    ExpressibleByStringLiteral
{
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public static let asc = Self(rawValue: "asc")
    public static let desc = Self(rawValue: "desc")
}

public struct OpenAIChatCompletionModel: RawRepresentable, Sendable, Equatable, Hashable,
    ExpressibleByStringLiteral, Encodable
{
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

    public static let gpt4o = Self(rawValue: "gpt-4o")
    public static let gpt4oMini = Self(rawValue: "gpt-4o-mini")
    public static let gpt41 = Self(rawValue: "gpt-4.1")
    public static let gpt41Mini = Self(rawValue: "gpt-4.1-mini")
}

public struct OpenAIChatCompletionMessage: Codable, Sendable, Equatable {
    public let role: OpenAIChatCompletionMessageRole
    public let content: String?
    public let name: String?
    public let toolCallID: String?
    public let refusal: String?

    public init(
        role: OpenAIChatCompletionMessageRole,
        content: String? = nil,
        name: String? = nil,
        toolCallID: String? = nil,
        refusal: String? = nil
    ) {
        self.role = role
        self.content = content
        self.name = name
        self.toolCallID = toolCallID
        self.refusal = refusal
    }

    public static func system(_ content: String, name: String? = nil) -> Self {
        Self(role: .system, content: content, name: name)
    }

    public static func developer(_ content: String, name: String? = nil) -> Self {
        Self(role: .developer, content: content, name: name)
    }

    public static func user(_ content: String, name: String? = nil) -> Self {
        Self(role: .user, content: content, name: name)
    }

    public static func assistant(
        _ content: String? = nil,
        name: String? = nil,
        refusal: String? = nil
    ) -> Self {
        Self(role: .assistant, content: content, name: name, refusal: refusal)
    }

    public static func tool(_ content: String, toolCallID: String) -> Self {
        Self(role: .tool, content: content, toolCallID: toolCallID)
    }

    enum CodingKeys: String, CodingKey {
        case role
        case content
        case name
        case toolCallID = "tool_call_id"
        case refusal
    }
}

public struct OpenAIChatCompletionMessageRole: RawRepresentable, Codable, Sendable, Equatable, Hashable,
    ExpressibleByStringLiteral
{
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let system = Self(rawValue: "system")
    public static let developer = Self(rawValue: "developer")
    public static let user = Self(rawValue: "user")
    public static let assistant = Self(rawValue: "assistant")
    public static let tool = Self(rawValue: "tool")
}

public struct OpenAIChatCompletion: Decodable, Sendable, Equatable {
    public let id: String
    public let object: String?
    public let created: Int64?
    public let model: String
    public let choices: [OpenAIChatCompletionChoice]
    public let usage: OpenAIChatCompletionUsage?
    public let systemFingerprint: String?
    public let serviceTier: String?

    enum CodingKeys: String, CodingKey {
        case id
        case object
        case created
        case model
        case choices
        case usage
        case systemFingerprint = "system_fingerprint"
        case serviceTier = "service_tier"
    }
}

public struct OpenAIChatCompletionList: Decodable, Sendable, Equatable {
    public let object: String?
    public let data: [OpenAIChatCompletion]
    public let firstID: String?
    public let lastID: String?
    public let hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case object
        case data
        case firstID = "first_id"
        case lastID = "last_id"
        case hasMore = "has_more"
    }
}

public struct OpenAIChatCompletionDeleted: Decodable, Sendable, Equatable {
    public let id: String
    public let deleted: Bool
    public let object: String?
}

public struct OpenAIChatCompletionMessageList: Decodable, Sendable, Equatable {
    public let object: String?
    public let data: [OpenAIChatCompletionStoredMessage]
    public let firstID: String?
    public let lastID: String?
    public let hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case object
        case data
        case firstID = "first_id"
        case lastID = "last_id"
        case hasMore = "has_more"
    }
}

public struct OpenAIChatCompletionStoredMessage: Decodable, Sendable, Equatable {
    public let id: String
    public let role: OpenAIChatCompletionMessageRole
    public let content: String?
    public let name: String?
    public let toolCallID: String?
    public let refusal: String?
    public let contentParts: [OpenAIChatCompletionStoredMessageContentPart]?

    enum CodingKeys: String, CodingKey {
        case id
        case role
        case content
        case name
        case toolCallID = "tool_call_id"
        case refusal
        case contentParts = "content_parts"
    }
}

public struct OpenAIChatCompletionStoredMessageContentPart: Decodable, Sendable, Equatable {
    public let type: String
    public let text: String?
    public let imageURL: OpenAIChatCompletionStoredMessageContentPartImageURL?

    enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }
}

public struct OpenAIChatCompletionStoredMessageContentPartImageURL: Decodable, Sendable, Equatable {
    public let url: String
    public let detail: String?
}

public struct OpenAIChatCompletionChoice: Decodable, Sendable, Equatable {
    public let index: Int64
    public let message: OpenAIChatCompletionMessage
    public let finishReason: String?

    enum CodingKeys: String, CodingKey {
        case index
        case message
        case finishReason = "finish_reason"
    }
}

public struct OpenAIChatCompletionUsage: Decodable, Sendable, Equatable {
    public let promptTokens: Int64?
    public let completionTokens: Int64?
    public let totalTokens: Int64?

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
    }
}

public struct OpenAIChatCompletionChunk: Decodable, Sendable, Equatable {
    public let id: String
    public let object: String?
    public let created: Int64?
    public let model: String?
    public let choices: [OpenAIChatCompletionChunkChoice]
    public let usage: OpenAIChatCompletionUsage?
    public let systemFingerprint: String?
    public let serviceTier: String?

    enum CodingKeys: String, CodingKey {
        case id
        case object
        case created
        case model
        case choices
        case usage
        case systemFingerprint = "system_fingerprint"
        case serviceTier = "service_tier"
    }
}

public struct OpenAIChatCompletionStreamError: Error, Sendable, Equatable {
    public let error: OpenAIError?
    public let rawJSON: Data?

    public var message: String {
        error?.message ?? "received error while streaming"
    }

    public init(error: OpenAIError?, rawJSON: Data?) {
        self.error = error
        self.rawJSON = rawJSON
    }

    internal init?(data: Data) {
        guard let payload = try? JSONDecoder().decode(StreamErrorPayload.self, from: data),
              payload.error != nil
        else {
            return nil
        }

        self.init(error: payload.error, rawJSON: data)
    }

    private struct StreamErrorPayload: Decodable {
        let error: OpenAIError?
    }
}

public struct OpenAIChatCompletionChunkChoice: Decodable, Sendable, Equatable {
    public let index: Int64
    public let delta: OpenAIChatCompletionChunkDelta
    public let finishReason: String?

    enum CodingKeys: String, CodingKey {
        case index
        case delta
        case finishReason = "finish_reason"
    }
}

public struct OpenAIChatCompletionChunkDelta: Decodable, Sendable, Equatable {
    public let role: OpenAIChatCompletionMessageRole?
    public let content: String?
    public let refusal: String?
}
