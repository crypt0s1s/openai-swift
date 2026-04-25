import Foundation

public extension OpenAIClient {
    var completions: OpenAICompletionsEndpoint {
        OpenAICompletionsEndpoint(client: self)
    }
}

public struct OpenAICompletionsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAICompletionCreateRequest) async throws -> OpenAICompletion {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "completions", body: body)
        return try JSONDecoder().decode(OpenAICompletion.self, from: response.body)
    }

    public func createStreaming(
        _ request: OpenAICompletionCreateRequest
    ) -> AsyncThrowingStream<OpenAICompletion, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let body = try JSONEncoder().encode(OpenAICompletionCreateStreamingRequest(request: request))
                    var didReceiveDone = false
                    for try await chunk in client.stream(method: "POST", path: "completions", body: body) {
                        guard !didReceiveDone else {
                            continue
                        }
                        if String(decoding: chunk.data, as: UTF8.self).hasPrefix("[DONE]") {
                            didReceiveDone = true
                            continue
                        }
                        if let streamError = OpenAICompletionStreamError(data: chunk.data) {
                            throw streamError
                        }
                        let decoded = try JSONDecoder().decode(OpenAICompletion.self, from: chunk.data)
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
}

private struct OpenAICompletionCreateStreamingRequest: Encodable {
    let request: OpenAICompletionCreateRequest
    let stream = true

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(request.model, forKey: .model)
        try container.encode(request.prompt, forKey: .prompt)
        try container.encodeIfPresent(request.bestOf, forKey: .bestOf)
        try container.encodeIfPresent(request.echo, forKey: .echo)
        try container.encodeIfPresent(request.frequencyPenalty, forKey: .frequencyPenalty)
        try container.encodeIfPresent(request.logitBias, forKey: .logitBias)
        try container.encodeIfPresent(request.logprobs, forKey: .logprobs)
        try container.encodeIfPresent(request.maxTokens, forKey: .maxTokens)
        try container.encodeIfPresent(request.n, forKey: .n)
        try container.encodeIfPresent(request.presencePenalty, forKey: .presencePenalty)
        try container.encodeIfPresent(request.seed, forKey: .seed)
        try container.encodeIfPresent(request.stop, forKey: .stop)
        try container.encodeIfPresent(request.streamOptions, forKey: .streamOptions)
        try container.encodeIfPresent(request.suffix, forKey: .suffix)
        try container.encodeIfPresent(request.temperature, forKey: .temperature)
        try container.encodeIfPresent(request.topP, forKey: .topP)
        try container.encodeIfPresent(request.user, forKey: .user)
        try container.encode(stream, forKey: .stream)
    }

    enum CodingKeys: String, CodingKey {
        case model
        case prompt
        case bestOf = "best_of"
        case echo
        case frequencyPenalty = "frequency_penalty"
        case logitBias = "logit_bias"
        case logprobs
        case maxTokens = "max_tokens"
        case n
        case presencePenalty = "presence_penalty"
        case seed
        case stop
        case streamOptions = "stream_options"
        case suffix
        case temperature
        case topP = "top_p"
        case user
        case stream
    }
}

public struct OpenAICompletionCreateRequest: Encodable, Sendable, Equatable {
    public let model: OpenAICompletionModel
    public let prompt: OpenAICompletionPrompt
    public let bestOf: Int64?
    public let echo: Bool?
    public let frequencyPenalty: Double?
    public let logitBias: [String: Int64]?
    public let logprobs: Int64?
    public let maxTokens: Int64?
    public let n: Int64?
    public let presencePenalty: Double?
    public let seed: Int64?
    public let stop: OpenAICompletionStop?
    public let streamOptions: OpenAIStreamOptions?
    public let suffix: String?
    public let temperature: Double?
    public let topP: Double?
    public let user: String?

    public init(
        model: OpenAICompletionModel,
        prompt: OpenAICompletionPrompt,
        bestOf: Int64? = nil,
        echo: Bool? = nil,
        frequencyPenalty: Double? = nil,
        logitBias: [String: Int64]? = nil,
        logprobs: Int64? = nil,
        maxTokens: Int64? = nil,
        n: Int64? = nil,
        presencePenalty: Double? = nil,
        seed: Int64? = nil,
        stop: OpenAICompletionStop? = nil,
        streamOptions: OpenAIStreamOptions? = nil,
        suffix: String? = nil,
        temperature: Double? = nil,
        topP: Double? = nil,
        user: String? = nil
    ) {
        self.model = model
        self.prompt = prompt
        self.bestOf = bestOf
        self.echo = echo
        self.frequencyPenalty = frequencyPenalty
        self.logitBias = logitBias
        self.logprobs = logprobs
        self.maxTokens = maxTokens
        self.n = n
        self.presencePenalty = presencePenalty
        self.seed = seed
        self.stop = stop
        self.streamOptions = streamOptions
        self.suffix = suffix
        self.temperature = temperature
        self.topP = topP
        self.user = user
    }

    enum CodingKeys: String, CodingKey {
        case model
        case prompt
        case bestOf = "best_of"
        case echo
        case frequencyPenalty = "frequency_penalty"
        case logitBias = "logit_bias"
        case logprobs
        case maxTokens = "max_tokens"
        case n
        case presencePenalty = "presence_penalty"
        case seed
        case stop
        case streamOptions = "stream_options"
        case suffix
        case temperature
        case topP = "top_p"
        case user
    }
}

public enum OpenAICompletionPrompt: Encodable, Sendable, Equatable {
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

public enum OpenAICompletionStop: Encodable, Sendable, Equatable {
    case string(String)
    case strings([String])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .strings(value):
            try container.encode(value)
        }
    }
}

public struct OpenAICompletionModel: RawRepresentable, Sendable, Equatable, Hashable,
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

    public static let gpt35TurboInstruct = Self(rawValue: "gpt-3.5-turbo-instruct")
    public static let davinci002 = Self(rawValue: "davinci-002")
    public static let babbage002 = Self(rawValue: "babbage-002")
}

public struct OpenAIStreamOptions: Encodable, Sendable, Equatable {
    public let includeObfuscation: Bool?
    public let includeUsage: Bool?

    public init(includeObfuscation: Bool? = nil, includeUsage: Bool? = nil) {
        self.includeObfuscation = includeObfuscation
        self.includeUsage = includeUsage
    }

    enum CodingKeys: String, CodingKey {
        case includeObfuscation = "include_obfuscation"
        case includeUsage = "include_usage"
    }
}

public struct OpenAICompletion: Decodable, Sendable, Equatable {
    public let id: String
    public let object: String?
    public let created: Int64?
    public let model: String
    public let choices: [OpenAICompletionChoice]
    public let usage: OpenAICompletionUsage?
    public let systemFingerprint: String?

    enum CodingKeys: String, CodingKey {
        case id
        case object
        case created
        case model
        case choices
        case usage
        case systemFingerprint = "system_fingerprint"
    }
}

public struct OpenAICompletionChoice: Decodable, Sendable, Equatable {
    public let finishReason: String?
    public let index: Int64
    public let text: String
    public let logprobs: OpenAICompletionChoiceLogprobs?

    enum CodingKeys: String, CodingKey {
        case finishReason = "finish_reason"
        case index
        case text
        case logprobs
    }
}

public struct OpenAICompletionChoiceLogprobs: Decodable, Sendable, Equatable {
    public let textOffset: [Int64]?
    public let tokenLogprobs: [Double?]?
    public let tokens: [String]?
    public let topLogprobs: [[String: Double]?]?

    enum CodingKeys: String, CodingKey {
        case textOffset = "text_offset"
        case tokenLogprobs = "token_logprobs"
        case tokens
        case topLogprobs = "top_logprobs"
    }
}

public struct OpenAICompletionUsage: Decodable, Sendable, Equatable {
    public let promptTokens: Int64?
    public let completionTokens: Int64?
    public let totalTokens: Int64?
    public let completionTokensDetails: OpenAICompletionUsageCompletionTokensDetails?
    public let promptTokensDetails: OpenAICompletionUsagePromptTokensDetails?

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case completionTokensDetails = "completion_tokens_details"
        case promptTokensDetails = "prompt_tokens_details"
    }
}

public struct OpenAICompletionUsageCompletionTokensDetails: Decodable, Sendable, Equatable {
    public let acceptedPredictionTokens: Int64?
    public let audioTokens: Int64?
    public let reasoningTokens: Int64?
    public let rejectedPredictionTokens: Int64?

    enum CodingKeys: String, CodingKey {
        case acceptedPredictionTokens = "accepted_prediction_tokens"
        case audioTokens = "audio_tokens"
        case reasoningTokens = "reasoning_tokens"
        case rejectedPredictionTokens = "rejected_prediction_tokens"
    }
}

public struct OpenAICompletionUsagePromptTokensDetails: Decodable, Sendable, Equatable {
    public let audioTokens: Int64?
    public let cachedTokens: Int64?

    enum CodingKeys: String, CodingKey {
        case audioTokens = "audio_tokens"
        case cachedTokens = "cached_tokens"
    }
}

public struct OpenAICompletionStreamError: Error, Sendable, Equatable {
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
