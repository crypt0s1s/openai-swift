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

    public func createStreaming(
        _ request: OpenAIResponseCreateRequest
    ) -> AsyncThrowingStream<OpenAIResponseStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let body = try JSONEncoder().encode(OpenAIResponseCreateStreamingRequest(request: request))
                    var didReceiveDone = false
                    for try await chunk in client.stream(method: "POST", path: "responses", body: body) {
                        guard !didReceiveDone else {
                            continue
                        }
                        if String(decoding: chunk.data, as: UTF8.self).hasPrefix("[DONE]") {
                            didReceiveDone = true
                            continue
                        }
                        let event = try OpenAIResponseStreamEvent(data: chunk.data, event: chunk.event)
                        if event.type == "error" || event.error != nil {
                            throw OpenAIResponseStreamError(event: event)
                        }
                        continuation.yield(event)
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

    public func get(
        _ responseID: String,
        query: OpenAIResponseGetRequest = OpenAIResponseGetRequest()
    ) async throws -> OpenAIResponse {
        guard !responseID.isEmpty else {
            throw OpenAIResponseError.missingResponseID
        }

        let response = try await client.send(
            method: "GET",
            path: responsePath(responseID, query: query)
        )
        return try JSONDecoder().decode(OpenAIResponse.self, from: response.body)
    }

    public func getStreaming(
        _ responseID: String,
        query: OpenAIResponseGetRequest = OpenAIResponseGetRequest()
    ) -> AsyncThrowingStream<OpenAIResponseStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            guard !responseID.isEmpty else {
                continuation.finish(throwing: OpenAIResponseError.missingResponseID)
                return
            }

            let task = Task {
                do {
                    var didReceiveDone = false
                    for try await chunk in client.stream(
                        method: "GET",
                        path: responsePath(responseID, query: query, stream: true)
                    ) {
                        guard !didReceiveDone else {
                            continue
                        }
                        if String(decoding: chunk.data, as: UTF8.self).hasPrefix("[DONE]") {
                            didReceiveDone = true
                            continue
                        }
                        let event = try OpenAIResponseStreamEvent(data: chunk.data, event: chunk.event)
                        if event.type == "error" || event.error != nil {
                            throw OpenAIResponseStreamError(event: event)
                        }
                        continuation.yield(event)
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

    public func cancel(_ responseID: String) async throws -> OpenAIResponse {
        guard !responseID.isEmpty else {
            throw OpenAIResponseError.missingResponseID
        }

        let response = try await client.send(
            method: "POST",
            path: "\(responseBasePath(responseID))/cancel"
        )
        return try JSONDecoder().decode(OpenAIResponse.self, from: response.body)
    }

    public func delete(_ responseID: String) async throws {
        guard !responseID.isEmpty else {
            throw OpenAIResponseError.missingResponseID
        }

        _ = try await client.send(
            method: "DELETE",
            path: responseBasePath(responseID),
            accept: "*/*"
        )
    }

    private func responsePath(
        _ responseID: String,
        query: OpenAIResponseGetRequest,
        stream: Bool = false
    ) -> String {
        var queryItems = query.queryItems
        if stream {
            queryItems.append(URLQueryItem(name: "stream", value: "true"))
        }

        guard !queryItems.isEmpty else {
            return responseBasePath(responseID)
        }

        var components = URLComponents()
        components.queryItems = queryItems
        let query = components.percentEncodedQuery ?? ""
        return "\(responseBasePath(responseID))?\(query)"
    }

    private func responseBasePath(_ responseID: String) -> String {
        "responses/\(percentEncodedOpenAIPathSegment(responseID))"
    }
}

private struct OpenAIResponseCreateStreamingRequest: Encodable {
    let request: OpenAIResponseCreateRequest
    let stream = true

    init(request: OpenAIResponseCreateRequest) {
        self.request = request
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: OpenAIResponseCreateRequest.CodingKeys.self)
        try request.encodeFields(to: &container)
        try container.encode(stream, forKey: .stream)
    }
}

public struct OpenAIResponseGetRequest: Sendable, Equatable {
    public let include: [OpenAIResponseIncludable]
    public let includeObfuscation: Bool?
    public let startingAfter: Int64?

    public init(
        include: [OpenAIResponseIncludable] = [],
        includeObfuscation: Bool? = nil,
        startingAfter: Int64? = nil
    ) {
        self.include = include
        self.includeObfuscation = includeObfuscation
        self.startingAfter = startingAfter
    }

    internal var queryItems: [URLQueryItem] {
        var items = include.map { URLQueryItem(name: "include[]", value: $0.rawValue) }

        if let includeObfuscation {
            items.append(URLQueryItem(name: "include_obfuscation", value: includeObfuscation ? "true" : "false"))
        }

        if let startingAfter {
            items.append(URLQueryItem(name: "starting_after", value: String(startingAfter)))
        }

        return items
    }
}

public struct OpenAIResponseIncludable: RawRepresentable, Encodable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let fileSearchCallResults = Self(rawValue: "file_search_call.results")
    public static let webSearchCallResults = Self(rawValue: "web_search_call.results")
    public static let webSearchCallActionSources = Self(rawValue: "web_search_call.action.sources")
    public static let messageInputImageImageURL = Self(rawValue: "message.input_image.image_url")
    public static let computerCallOutputOutputImageURL = Self(rawValue: "computer_call_output.output.image_url")
    public static let codeInterpreterCallOutputs = Self(rawValue: "code_interpreter_call.outputs")
    public static let reasoningEncryptedContent = Self(rawValue: "reasoning.encrypted_content")
    public static let messageOutputTextLogprobs = Self(rawValue: "message.output_text.logprobs")
}

public struct OpenAIResponseStreamEvent: Decodable, Sendable, Equatable {
    public let type: String
    public let sequenceNumber: Int?
    public let delta: String?
    public let arguments: String?
    public let name: String?
    public let text: String?
    public let annotation: OpenAIResponseTextAnnotation?
    public let annotationIndex: Int?
    public let item: OpenAIResponseOutputItem?
    public let itemID: String?
    public let outputIndex: Int?
    public let contentIndex: Int?
    public let response: OpenAIResponse?
    public let error: OpenAIError?
    public let rawJSON: Data?

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        sequenceNumber = try container.decodeIfPresent(Int.self, forKey: .sequenceNumber)
        delta = try container.decodeIfPresent(String.self, forKey: .delta)
        arguments = try container.decodeIfPresent(String.self, forKey: .arguments)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        annotation = try container.decodeIfPresent(OpenAIResponseTextAnnotation.self, forKey: .annotation)
        annotationIndex = try container.decodeIfPresent(Int.self, forKey: .annotationIndex)
        item = try container.decodeIfPresent(OpenAIResponseOutputItem.self, forKey: .item)
        itemID = try container.decodeIfPresent(String.self, forKey: .itemID)
        outputIndex = try container.decodeIfPresent(Int.self, forKey: .outputIndex)
        contentIndex = try container.decodeIfPresent(Int.self, forKey: .contentIndex)
        response = try container.decodeIfPresent(OpenAIResponse.self, forKey: .response)
        error = try container.decodeIfPresent(OpenAIError.self, forKey: .error)
        rawJSON = nil
    }

    internal init(data: Data, event: String?) throws {
        let decoded = try JSONDecoder().decode(StreamEventPayload.self, from: data)
        guard let decodedType = decoded.type ?? event ?? (decoded.error == nil ? nil : "error") else {
            throw DecodingError.keyNotFound(
                CodingKeys.type,
                DecodingError.Context(codingPath: [], debugDescription: "Missing stream event type")
            )
        }

        type = decodedType
        sequenceNumber = decoded.sequenceNumber
        delta = decoded.delta
        arguments = decoded.arguments
        name = decoded.name
        text = decoded.text
        annotation = decoded.annotation
        annotationIndex = decoded.annotationIndex
        item = decoded.item
        itemID = decoded.itemID
        outputIndex = decoded.outputIndex
        contentIndex = decoded.contentIndex
        response = decoded.response
        error = decoded.error
        rawJSON = data
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case sequenceNumber = "sequence_number"
        case delta
        case arguments
        case name
        case text
        case annotation
        case annotationIndex = "annotation_index"
        case item
        case itemID = "item_id"
        case outputIndex = "output_index"
        case contentIndex = "content_index"
        case response
        case error
    }

    private struct StreamEventPayload: Decodable {
        let type: String?
        let sequenceNumber: Int?
        let delta: String?
        let arguments: String?
        let name: String?
        let text: String?
        let annotation: OpenAIResponseTextAnnotation?
        let annotationIndex: Int?
        let item: OpenAIResponseOutputItem?
        let itemID: String?
        let outputIndex: Int?
        let contentIndex: Int?
        let response: OpenAIResponse?
        let error: OpenAIError?

        private enum CodingKeys: String, CodingKey {
            case type
            case sequenceNumber = "sequence_number"
            case delta
            case arguments
            case name
            case text
            case annotation
            case annotationIndex = "annotation_index"
            case item
            case itemID = "item_id"
            case outputIndex = "output_index"
            case contentIndex = "content_index"
            case response
            case error
        }
    }
}

public struct OpenAIResponseStreamError: Error, Sendable, Equatable {
    public let event: OpenAIResponseStreamEvent
    public let error: OpenAIError?
    public let rawJSON: Data?

    public var message: String {
        error?.message ?? "received error while streaming"
    }

    public init(event: OpenAIResponseStreamEvent) {
        self.event = event
        self.error = event.error
        rawJSON = event.rawJSON
    }
}

public struct OpenAIResponseCreateRequest: Encodable, Sendable, Equatable {
    public let model: String?
    public let input: OpenAIResponseInput
    public let instructions: String?
    public let prompt: OpenAIResponsePrompt?
    public let previousResponseID: String?
    public let conversation: String?
    public let tools: [OpenAIResponseTool]
    public let includeEmptyTools: Bool
    public let include: [OpenAIResponseIncludable]
    public let toolChoice: OpenAIResponseToolChoice?
    public let text: OpenAIResponseTextConfig?
    public let maxOutputTokens: Int?
    public let parallelToolCalls: Bool?
    public let maxToolCalls: Int?
    public let temperature: Double?
    public let topP: Double?
    public let store: Bool?
    public let truncation: OpenAIResponseTruncation?
    public let reasoning: OpenAIResponseReasoning?
    public let metadata: [String: String]?

    public init(
        model: String? = nil,
        input: OpenAIResponseInput,
        instructions: String? = nil,
        prompt: OpenAIResponsePrompt? = nil,
        previousResponseID: String? = nil,
        conversation: String? = nil,
        tools: [OpenAIResponseTool] = [],
        includeEmptyTools: Bool = false,
        include: [OpenAIResponseIncludable] = [],
        toolChoice: OpenAIResponseToolChoice? = nil,
        text: OpenAIResponseTextConfig? = nil,
        maxOutputTokens: Int? = nil,
        parallelToolCalls: Bool? = nil,
        maxToolCalls: Int? = nil,
        temperature: Double? = nil,
        topP: Double? = nil,
        store: Bool? = nil,
        truncation: OpenAIResponseTruncation? = nil,
        reasoning: OpenAIResponseReasoning? = nil,
        metadata: [String: String]? = nil
    ) {
        self.model = model
        self.input = input
        self.instructions = instructions
        self.prompt = prompt
        self.previousResponseID = previousResponseID
        self.conversation = conversation
        self.tools = tools
        self.includeEmptyTools = includeEmptyTools
        self.include = include
        self.toolChoice = toolChoice
        self.text = text
        self.maxOutputTokens = maxOutputTokens
        self.parallelToolCalls = parallelToolCalls
        self.maxToolCalls = maxToolCalls
        self.temperature = temperature
        self.topP = topP
        self.store = store
        self.truncation = truncation
        self.reasoning = reasoning
        self.metadata = metadata
    }

    public init(
        model: String? = nil,
        input: String,
        instructions: String? = nil,
        prompt: OpenAIResponsePrompt? = nil,
        previousResponseID: String? = nil,
        conversation: String? = nil,
        tools: [OpenAIResponseTool] = [],
        includeEmptyTools: Bool = false,
        include: [OpenAIResponseIncludable] = [],
        toolChoice: OpenAIResponseToolChoice? = nil,
        text: OpenAIResponseTextConfig? = nil,
        maxOutputTokens: Int? = nil,
        parallelToolCalls: Bool? = nil,
        maxToolCalls: Int? = nil,
        temperature: Double? = nil,
        topP: Double? = nil,
        store: Bool? = nil,
        truncation: OpenAIResponseTruncation? = nil,
        reasoning: OpenAIResponseReasoning? = nil,
        metadata: [String: String]? = nil
    ) {
        self.init(
            model: model,
            input: .text(input),
            instructions: instructions,
            prompt: prompt,
            previousResponseID: previousResponseID,
            conversation: conversation,
            tools: tools,
            includeEmptyTools: includeEmptyTools,
            include: include,
            toolChoice: toolChoice,
            text: text,
            maxOutputTokens: maxOutputTokens,
            parallelToolCalls: parallelToolCalls,
            maxToolCalls: maxToolCalls,
            temperature: temperature,
            topP: topP,
            store: store,
            truncation: truncation,
            reasoning: reasoning,
            metadata: metadata
        )
    }

    public init(
        model: String? = nil,
        input: [OpenAIResponseInputMessage],
        instructions: String? = nil,
        prompt: OpenAIResponsePrompt? = nil,
        previousResponseID: String? = nil,
        conversation: String? = nil,
        tools: [OpenAIResponseTool] = [],
        includeEmptyTools: Bool = false,
        include: [OpenAIResponseIncludable] = [],
        toolChoice: OpenAIResponseToolChoice? = nil,
        text: OpenAIResponseTextConfig? = nil,
        maxOutputTokens: Int? = nil,
        parallelToolCalls: Bool? = nil,
        maxToolCalls: Int? = nil,
        temperature: Double? = nil,
        topP: Double? = nil,
        store: Bool? = nil,
        truncation: OpenAIResponseTruncation? = nil,
        reasoning: OpenAIResponseReasoning? = nil,
        metadata: [String: String]? = nil
    ) {
        self.init(
            model: model,
            input: .messages(input),
            instructions: instructions,
            prompt: prompt,
            previousResponseID: previousResponseID,
            conversation: conversation,
            tools: tools,
            includeEmptyTools: includeEmptyTools,
            include: include,
            toolChoice: toolChoice,
            text: text,
            maxOutputTokens: maxOutputTokens,
            parallelToolCalls: parallelToolCalls,
            maxToolCalls: maxToolCalls,
            temperature: temperature,
            topP: topP,
            store: store,
            truncation: truncation,
            reasoning: reasoning,
            metadata: metadata
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try encodeFields(to: &container)
    }

    fileprivate func encodeFields(to container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encodeIfPresent(model, forKey: .model)
        try container.encode(input, forKey: .input)
        try container.encodeIfPresent(instructions, forKey: .instructions)
        try container.encodeIfPresent(prompt, forKey: .prompt)
        try container.encodeIfPresent(previousResponseID, forKey: .previousResponseID)
        try container.encodeIfPresent(conversation, forKey: .conversation)
        if !tools.isEmpty || includeEmptyTools {
            try container.encode(tools, forKey: .tools)
        }
        if !include.isEmpty {
            try container.encode(include, forKey: .include)
        }
        try container.encodeIfPresent(toolChoice, forKey: .toolChoice)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(maxOutputTokens, forKey: .maxOutputTokens)
        try container.encodeIfPresent(parallelToolCalls, forKey: .parallelToolCalls)
        try container.encodeIfPresent(maxToolCalls, forKey: .maxToolCalls)
        try container.encodeIfPresent(temperature, forKey: .temperature)
        try container.encodeIfPresent(topP, forKey: .topP)
        try container.encodeIfPresent(store, forKey: .store)
        try container.encodeIfPresent(truncation, forKey: .truncation)
        try container.encodeIfPresent(reasoning, forKey: .reasoning)
        try container.encodeIfPresent(metadata, forKey: .metadata)
    }

    fileprivate enum CodingKeys: String, CodingKey {
        case model
        case input
        case instructions
        case prompt
        case previousResponseID = "previous_response_id"
        case conversation
        case tools
        case include
        case toolChoice = "tool_choice"
        case text
        case maxOutputTokens = "max_output_tokens"
        case parallelToolCalls = "parallel_tool_calls"
        case maxToolCalls = "max_tool_calls"
        case temperature
        case topP = "top_p"
        case store
        case truncation
        case reasoning
        case metadata
        case stream
    }

}

public struct OpenAIResponseTruncation: RawRepresentable, Encodable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let auto = Self(rawValue: "auto")
    public static let disabled = Self(rawValue: "disabled")
}

public struct OpenAIResponseReasoning: Encodable, Sendable, Equatable, Hashable {
    public let effort: OpenAIResponseReasoningEffort?
    public let summary: OpenAIResponseReasoningSummary?

    public init(
        effort: OpenAIResponseReasoningEffort? = nil,
        summary: OpenAIResponseReasoningSummary? = nil
    ) {
        self.effort = effort
        self.summary = summary
    }
}

public struct OpenAIResponseReasoningEffort: RawRepresentable, Encodable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let none = Self(rawValue: "none")
    public static let minimal = Self(rawValue: "minimal")
    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
    public static let xhigh = Self(rawValue: "xhigh")
}

public struct OpenAIResponseReasoningSummary: RawRepresentable, Encodable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let auto = Self(rawValue: "auto")
    public static let concise = Self(rawValue: "concise")
    public static let detailed = Self(rawValue: "detailed")
}

public struct OpenAIResponsePrompt: Encodable, Sendable, Equatable {
    public let id: String
    public let version: String?
    public let variables: [String: OpenAIResponsePromptVariable]

    public init(
        id: String,
        version: String? = nil,
        variables: [String: OpenAIResponsePromptVariable] = [:]
    ) {
        self.id = id
        self.version = version
        self.variables = variables
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(version, forKey: .version)
        if !variables.isEmpty {
            try container.encode(variables, forKey: .variables)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case version
        case variables
    }
}

public enum OpenAIResponsePromptVariable: Encodable, Sendable, Equatable, ExpressibleByStringLiteral {
    case string(String)
    case inputContent(OpenAIResponseInputContent)

    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public static func inputText(_ text: String) -> Self {
        .inputContent(.inputText(text))
    }

    public static func inputImage(_ content: OpenAIResponseInputImageContent) -> Self {
        .inputContent(.inputImage(content))
    }

    public static func inputFile(_ content: OpenAIResponseInputFileContent) -> Self {
        .inputContent(.inputFile(content))
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .string(value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case let .inputContent(content):
            try content.encode(to: encoder)
        }
    }
}

public enum OpenAIResponseInput: Encodable, Sendable, Equatable {
    case text(String)
    case messages([OpenAIResponseInputMessage])
    case items([OpenAIResponseInputItem])

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .text(text):
            var container = encoder.singleValueContainer()
            try container.encode(text)
        case let .messages(messages):
            var container = encoder.singleValueContainer()
            try container.encode(messages)
        case let .items(items):
            var container = encoder.singleValueContainer()
            try container.encode(items)
        }
    }
}

public struct OpenAIResponseInputMessage: Encodable, Sendable, Equatable {
    public let role: String
    public let content: OpenAIResponseInputMessageContent

    public init(role: String, content: String) {
        self.role = role
        self.content = .text(content)
    }

    public init(role: String, content: [OpenAIResponseInputContent]) {
        self.role = role
        self.content = .content(content)
    }
}

public enum OpenAIResponseInputMessageContent: Encodable, Sendable, Equatable {
    case text(String)
    case content([OpenAIResponseInputContent])

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .text(text):
            var container = encoder.singleValueContainer()
            try container.encode(text)
        case let .content(content):
            var container = encoder.singleValueContainer()
            try container.encode(content)
        }
    }
}

public enum OpenAIResponseInputContent: Encodable, Sendable, Equatable {
    case inputText(OpenAIResponseInputTextContent)
    case inputImage(OpenAIResponseInputImageContent)
    case inputFile(OpenAIResponseInputFileContent)

    public static func inputText(_ text: String) -> Self {
        .inputText(OpenAIResponseInputTextContent(text: text))
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .inputText(content):
            try content.encode(to: encoder)
        case let .inputImage(content):
            try content.encode(to: encoder)
        case let .inputFile(content):
            try content.encode(to: encoder)
        }
    }
}

public struct OpenAIResponseInputTextContent: Encodable, Sendable, Equatable {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case text
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("input_text", forKey: .type)
        try container.encode(text, forKey: .text)
    }
}

public struct OpenAIResponseInputImageContent: Encodable, Sendable, Equatable {
    public let imageURL: String?
    public let fileID: String?
    public let detail: String?

    public init(imageURL: String? = nil, fileID: String? = nil, detail: String? = nil) {
        self.imageURL = imageURL
        self.fileID = fileID
        self.detail = detail
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case imageURL = "image_url"
        case fileID = "file_id"
        case detail
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("input_image", forKey: .type)
        try container.encodeIfPresent(imageURL, forKey: .imageURL)
        try container.encodeIfPresent(fileID, forKey: .fileID)
        try container.encodeIfPresent(detail, forKey: .detail)
    }
}

public struct OpenAIResponseInputFileContent: Encodable, Sendable, Equatable {
    public let fileID: String?
    public let fileData: String?
    public let fileURL: String?
    public let filename: String?
    public let detail: String?

    public init(
        fileID: String? = nil,
        fileData: String? = nil,
        fileURL: String? = nil,
        filename: String? = nil,
        detail: String? = nil
    ) {
        self.fileID = fileID
        self.fileData = fileData
        self.fileURL = fileURL
        self.filename = filename
        self.detail = detail
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case fileID = "file_id"
        case fileData = "file_data"
        case fileURL = "file_url"
        case filename
        case detail
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("input_file", forKey: .type)
        try container.encodeIfPresent(fileID, forKey: .fileID)
        try container.encodeIfPresent(fileData, forKey: .fileData)
        try container.encodeIfPresent(fileURL, forKey: .fileURL)
        try container.encodeIfPresent(filename, forKey: .filename)
        try container.encodeIfPresent(detail, forKey: .detail)
    }
}

public enum OpenAIResponseInputItem: Encodable, Sendable, Equatable {
    case message(OpenAIResponseInputMessage)
    case functionCall(OpenAIResponseFunctionCallInputItem)
    case functionCallOutput(OpenAIResponseFunctionCallOutputInputItem)
    case mcpApprovalResponse(OpenAIResponseMCPApprovalResponseInputItem)

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .message(message):
            try message.encode(to: encoder)
        case let .functionCall(call):
            try call.encode(to: encoder)
        case let .functionCallOutput(output):
            try output.encode(to: encoder)
        case let .mcpApprovalResponse(response):
            try response.encode(to: encoder)
        }
    }
}

public struct OpenAIResponseMCPApprovalResponseInputItem: Encodable, Sendable, Equatable {
    public let approvalRequestID: String
    public let approve: Bool
    public let reason: String?

    public init(approvalRequestID: String, approve: Bool, reason: String? = nil) {
        self.approvalRequestID = approvalRequestID
        self.approve = approve
        self.reason = reason
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case approvalRequestID = "approval_request_id"
        case approve
        case reason
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("mcp_approval_response", forKey: .type)
        try container.encode(approvalRequestID, forKey: .approvalRequestID)
        try container.encode(approve, forKey: .approve)
        try container.encodeIfPresent(reason, forKey: .reason)
    }
}

public struct OpenAIResponseFunctionCallInputItem: Encodable, Sendable, Equatable {
    public let callID: String
    public let name: String
    public let arguments: String

    public init(callID: String, name: String, arguments: String) {
        self.callID = callID
        self.name = name
        self.arguments = arguments
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case callID = "call_id"
        case name
        case arguments
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("function_call", forKey: .type)
        try container.encode(callID, forKey: .callID)
        try container.encode(name, forKey: .name)
        try container.encode(arguments, forKey: .arguments)
    }
}

public struct OpenAIResponseFunctionCallOutputInputItem: Encodable, Sendable, Equatable {
    public let callID: String
    public let output: String

    public init(callID: String, output: String) {
        self.callID = callID
        self.output = output
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case callID = "call_id"
        case output
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("function_call_output", forKey: .type)
        try container.encode(callID, forKey: .callID)
        try container.encode(output, forKey: .output)
    }
}

public typealias OpenAIJSONSchema = [String: OpenAIJSONValue]

public enum OpenAIJSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([OpenAIJSONValue])
    case object([String: OpenAIJSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([OpenAIJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: OpenAIJSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .integer(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }
}

public enum OpenAIResponseTool: Encodable, Sendable, Equatable {
    case function(OpenAIResponseFunctionTool)
    case fileSearch(OpenAIResponseFileSearchTool)
    case webSearch(OpenAIResponseWebSearchTool)
    case codeInterpreter(OpenAIResponseCodeInterpreterTool)
    case imageGeneration(OpenAIResponseImageGenerationTool)
    case mcp(OpenAIResponseMCPTool)

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .function(tool):
            try tool.encode(to: encoder)
        case let .fileSearch(tool):
            try tool.encode(to: encoder)
        case let .webSearch(tool):
            try tool.encode(to: encoder)
        case let .codeInterpreter(tool):
            try tool.encode(to: encoder)
        case let .imageGeneration(tool):
            try tool.encode(to: encoder)
        case let .mcp(tool):
            try tool.encode(to: encoder)
        }
    }
}

public struct OpenAIResponseFunctionTool: Encodable, Sendable, Equatable {
    public let name: String
    public let description: String?
    public let parameters: OpenAIJSONSchema
    public let strict: Bool?

    public init(
        name: String,
        parameters: OpenAIJSONSchema,
        description: String? = nil,
        strict: Bool? = true
    ) {
        self.name = name
        self.description = description
        self.parameters = parameters
        self.strict = strict
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case description
        case parameters
        case strict
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("function", forKey: .type)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(parameters, forKey: .parameters)
        try container.encodeIfPresent(strict, forKey: .strict)
    }
}

public enum OpenAIResponseMCPToolEndpoint: Sendable, Equatable {
    case serverURL(String)
    case connectorID(String)
}

public struct OpenAIResponseMCPTool: Encodable, Sendable, Equatable {
    public let serverLabel: String
    public let endpoint: OpenAIResponseMCPToolEndpoint?
    public let authorization: String?
    public let headers: [String: String]?
    public let allowedTools: OpenAIResponseMCPAllowedTools?
    public let requireApproval: OpenAIResponseMCPRequireApproval?
    public let serverDescription: String?

    public init(
        serverLabel: String,
        endpoint: OpenAIResponseMCPToolEndpoint? = nil,
        authorization: String? = nil,
        headers: [String: String]? = nil,
        allowedTools: OpenAIResponseMCPAllowedTools? = nil,
        requireApproval: OpenAIResponseMCPRequireApproval? = .never,
        serverDescription: String? = nil
    ) {
        self.serverLabel = serverLabel
        self.endpoint = endpoint
        self.authorization = authorization
        self.headers = headers
        self.allowedTools = allowedTools
        self.requireApproval = requireApproval
        self.serverDescription = serverDescription
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case serverLabel = "server_label"
        case serverURL = "server_url"
        case connectorID = "connector_id"
        case authorization
        case headers
        case allowedTools = "allowed_tools"
        case requireApproval = "require_approval"
        case serverDescription = "server_description"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("mcp", forKey: .type)
        try container.encode(serverLabel, forKey: .serverLabel)
        switch endpoint {
        case nil:
            break
        case let .serverURL(url):
            try container.encode(url, forKey: .serverURL)
        case let .connectorID(id):
            try container.encode(id, forKey: .connectorID)
        }
        try container.encodeIfPresent(authorization, forKey: .authorization)
        try container.encodeIfPresent(headers, forKey: .headers)
        try container.encodeIfPresent(allowedTools, forKey: .allowedTools)
        try container.encodeIfPresent(requireApproval, forKey: .requireApproval)
        try container.encodeIfPresent(serverDescription, forKey: .serverDescription)
    }
}

public enum OpenAIResponseMCPAllowedTools: Encodable, Sendable, Equatable {
    case names([String])

    private enum CodingKeys: String, CodingKey {
        case toolNames = "tool_names"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .names(names):
            try container.encode(names, forKey: .toolNames)
        }
    }
}

public enum OpenAIResponseMCPRequireApproval: Encodable, Sendable, Equatable {
    case never
    case always
    case filter(always: [String] = [], never: [String] = [])

    private enum CodingKeys: String, CodingKey {
        case always
        case never
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .never:
            var container = encoder.singleValueContainer()
            try container.encode("never")
        case .always:
            var container = encoder.singleValueContainer()
            try container.encode("always")
        case let .filter(always, never):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(OpenAIResponseMCPAllowedTools.names(always), forKey: .always)
            try container.encode(OpenAIResponseMCPAllowedTools.names(never), forKey: .never)
        }
    }
}

public typealias OpenAIFileSearchFilter = OpenAIVectorStoreSearchFilter
public typealias OpenAIFileSearchComparisonFilter = OpenAIVectorStoreSearchComparisonFilter
public typealias OpenAIFileSearchCompoundFilter = OpenAIVectorStoreSearchCompoundFilter

public struct OpenAIResponseFileSearchTool: Encodable, Sendable, Equatable {
    public let vectorStoreIDs: [String]
    public let filters: OpenAIFileSearchFilter?
    public let maxNumResults: Int64?
    public let rankingOptions: OpenAIResponseFileSearchRankingOptions?

    public init(
        vectorStoreIDs: [String],
        filters: OpenAIFileSearchFilter? = nil,
        maxNumResults: Int64? = nil,
        rankingOptions: OpenAIResponseFileSearchRankingOptions? = nil
    ) {
        self.vectorStoreIDs = vectorStoreIDs
        self.filters = filters
        self.maxNumResults = maxNumResults
        self.rankingOptions = rankingOptions
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case vectorStoreIDs = "vector_store_ids"
        case filters
        case maxNumResults = "max_num_results"
        case rankingOptions = "ranking_options"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("file_search", forKey: .type)
        try container.encode(vectorStoreIDs, forKey: .vectorStoreIDs)
        try container.encodeIfPresent(filters, forKey: .filters)
        try container.encodeIfPresent(maxNumResults, forKey: .maxNumResults)
        try container.encodeIfPresent(rankingOptions, forKey: .rankingOptions)
    }
}

public struct OpenAIResponseFileSearchRankingOptions: Encodable, Sendable, Equatable {
    public let ranker: OpenAIResponseFileSearchRanker?
    public let scoreThreshold: Double?
    public let hybridSearch: OpenAIResponseFileSearchHybridSearch?

    public init(
        ranker: OpenAIResponseFileSearchRanker? = nil,
        scoreThreshold: Double? = nil,
        hybridSearch: OpenAIResponseFileSearchHybridSearch? = nil
    ) {
        self.ranker = ranker
        self.scoreThreshold = scoreThreshold
        self.hybridSearch = hybridSearch
    }

    private enum CodingKeys: String, CodingKey {
        case ranker
        case scoreThreshold = "score_threshold"
        case hybridSearch = "hybrid_search"
    }
}

public struct OpenAIResponseCodeInterpreterTool: Encodable, Sendable, Equatable {
    public let container: OpenAIResponseCodeInterpreterContainer

    public init(container: OpenAIResponseCodeInterpreterContainer = .auto()) {
        self.container = container
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case container
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("code_interpreter", forKey: .type)
        try container.encode(self.container, forKey: .container)
    }
}

public enum OpenAIResponseCodeInterpreterContainer: Encodable, Sendable, Equatable {
    case auto(fileIDs: [String] = [], memoryLimit: OpenAIResponseCodeInterpreterMemoryLimit? = nil)
    case id(String)

    private enum CodingKeys: String, CodingKey {
        case type
        case fileIDs = "file_ids"
        case memoryLimit = "memory_limit"
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .auto(fileIDs, memoryLimit):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("auto", forKey: .type)
            if !fileIDs.isEmpty {
                try container.encode(fileIDs, forKey: .fileIDs)
            }
            try container.encodeIfPresent(memoryLimit, forKey: .memoryLimit)
        case let .id(id):
            var container = encoder.singleValueContainer()
            try container.encode(id)
        }
    }
}

public struct OpenAIResponseCodeInterpreterMemoryLimit: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let oneGB: Self = "1g"
    public static let fourGB: Self = "4g"
    public static let sixteenGB: Self = "16g"
    public static let sixtyFourGB: Self = "64g"
}

public struct OpenAIResponseImageGenerationTool: Encodable, Sendable, Equatable {
    public let model: String?
    public let action: OpenAIResponseImageGenerationAction?
    public let size: OpenAIResponseImageGenerationSize?
    public let quality: OpenAIResponseImageGenerationQuality?
    public let inputFidelity: OpenAIResponseImageGenerationInputFidelity?
    public let inputImageMask: OpenAIResponseImageGenerationInputImageMask?
    public let outputFormat: OpenAIResponseImageGenerationOutputFormat?
    public let background: OpenAIResponseImageGenerationBackground?
    public let moderation: OpenAIResponseImageGenerationModeration?
    public let outputCompression: Int?
    public let partialImages: Int?

    public init(
        model: String? = nil,
        action: OpenAIResponseImageGenerationAction? = nil,
        size: OpenAIResponseImageGenerationSize? = nil,
        quality: OpenAIResponseImageGenerationQuality? = nil,
        inputFidelity: OpenAIResponseImageGenerationInputFidelity? = nil,
        inputImageMask: OpenAIResponseImageGenerationInputImageMask? = nil,
        outputFormat: OpenAIResponseImageGenerationOutputFormat? = nil,
        background: OpenAIResponseImageGenerationBackground? = nil,
        moderation: OpenAIResponseImageGenerationModeration? = nil,
        outputCompression: Int? = nil,
        partialImages: Int? = nil
    ) {
        self.model = model
        self.action = action
        self.size = size
        self.quality = quality
        self.inputFidelity = inputFidelity
        self.inputImageMask = inputImageMask
        self.outputFormat = outputFormat
        self.background = background
        self.moderation = moderation
        self.outputCompression = outputCompression
        self.partialImages = partialImages
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case model
        case action
        case size
        case quality
        case inputFidelity = "input_fidelity"
        case inputImageMask = "input_image_mask"
        case outputFormat = "output_format"
        case background
        case moderation
        case outputCompression = "output_compression"
        case partialImages = "partial_images"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("image_generation", forKey: .type)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(action, forKey: .action)
        try container.encodeIfPresent(size, forKey: .size)
        try container.encodeIfPresent(quality, forKey: .quality)
        try container.encodeIfPresent(inputFidelity, forKey: .inputFidelity)
        try container.encodeIfPresent(inputImageMask, forKey: .inputImageMask)
        try container.encodeIfPresent(outputFormat, forKey: .outputFormat)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(moderation, forKey: .moderation)
        try container.encodeIfPresent(outputCompression, forKey: .outputCompression)
        try container.encodeIfPresent(partialImages, forKey: .partialImages)
    }
}

public struct OpenAIResponseImageGenerationAction: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let generate = Self(rawValue: "generate")
    public static let edit = Self(rawValue: "edit")
    public static let auto = Self(rawValue: "auto")
}

public struct OpenAIResponseImageGenerationSize: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let square = Self(rawValue: "1024x1024")
    public static let portrait = Self(rawValue: "1024x1536")
    public static let landscape = Self(rawValue: "1536x1024")
}

public struct OpenAIResponseImageGenerationQuality: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
}

public struct OpenAIResponseImageGenerationInputFidelity: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let high = Self(rawValue: "high")
    public static let low = Self(rawValue: "low")
}

public struct OpenAIResponseImageGenerationInputImageMask: Encodable, Sendable, Equatable {
    public let fileID: String?
    public let imageURL: String?

    public init(fileID: String? = nil, imageURL: String? = nil) {
        self.fileID = fileID
        self.imageURL = imageURL
    }

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case imageURL = "image_url"
    }
}

public struct OpenAIResponseImageGenerationOutputFormat: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let png = Self(rawValue: "png")
    public static let jpeg = Self(rawValue: "jpeg")
    public static let webp = Self(rawValue: "webp")
}

public struct OpenAIResponseImageGenerationBackground: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let transparent = Self(rawValue: "transparent")
    public static let opaque = Self(rawValue: "opaque")
}

public struct OpenAIResponseImageGenerationModeration: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let low = Self(rawValue: "low")
}

public struct OpenAIResponseWebSearchTool: Encodable, Sendable, Equatable {
    public let searchContextSize: OpenAIResponseWebSearchContextSize
    public let userLocation: OpenAIResponseWebSearchUserLocation?
    public let filters: OpenAIResponseWebSearchFilters?
    public let externalWebAccess: Bool?

    public init(
        searchContextSize: OpenAIResponseWebSearchContextSize = .medium,
        userLocation: OpenAIResponseWebSearchUserLocation? = nil,
        filters: OpenAIResponseWebSearchFilters? = nil,
        externalWebAccess: Bool? = nil
    ) {
        self.searchContextSize = searchContextSize
        self.userLocation = userLocation
        self.filters = filters
        self.externalWebAccess = externalWebAccess
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case searchContextSize = "search_context_size"
        case userLocation = "user_location"
        case filters
        case externalWebAccess = "external_web_access"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("web_search", forKey: .type)
        try container.encode(searchContextSize, forKey: .searchContextSize)
        try container.encodeIfPresent(userLocation, forKey: .userLocation)
        try container.encodeIfPresent(filters, forKey: .filters)
        try container.encodeIfPresent(externalWebAccess, forKey: .externalWebAccess)
    }
}

public struct OpenAIResponseWebSearchContextSize: RawRepresentable, ExpressibleByStringLiteral, Encodable, Sendable, Equatable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
}

public struct OpenAIResponseWebSearchUserLocation: Encodable, Sendable, Equatable {
    public let country: String?
    public let city: String?
    public let region: String?
    public let timezone: String?

    public init(
        country: String? = nil,
        city: String? = nil,
        region: String? = nil,
        timezone: String? = nil
    ) {
        self.country = country
        self.city = city
        self.region = region
        self.timezone = timezone
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case country
        case city
        case region
        case timezone
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("approximate", forKey: .type)
        try container.encodeIfPresent(country, forKey: .country)
        try container.encodeIfPresent(city, forKey: .city)
        try container.encodeIfPresent(region, forKey: .region)
        try container.encodeIfPresent(timezone, forKey: .timezone)
    }
}

public struct OpenAIResponseWebSearchFilters: Encodable, Sendable, Equatable {
    public let allowedDomains: [String]

    public init(allowedDomains: [String]) {
        self.allowedDomains = allowedDomains
    }

    private enum CodingKeys: String, CodingKey {
        case allowedDomains = "allowed_domains"
    }
}

public struct OpenAIResponseFileSearchHybridSearch: Encodable, Sendable, Equatable {
    public let embeddingWeight: Double
    public let textWeight: Double

    public init(embeddingWeight: Double, textWeight: Double) {
        self.embeddingWeight = embeddingWeight
        self.textWeight = textWeight
    }

    private enum CodingKeys: String, CodingKey {
        case embeddingWeight = "embedding_weight"
        case textWeight = "text_weight"
    }
}

public struct OpenAIResponseFileSearchRanker: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let default2024_11_15 = Self(rawValue: "default-2024-11-15")
}

public enum OpenAIResponseToolChoice: Encodable, Sendable, Equatable {
    case auto
    case none
    case required
    case function(name: String)
    case hosted(type: OpenAIResponseHostedToolChoiceType)
    case mcp(serverLabel: String, name: String? = nil)

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .auto:
            var container = encoder.singleValueContainer()
            try container.encode("auto")
        case .none:
            var container = encoder.singleValueContainer()
            try container.encode("none")
        case .required:
            var container = encoder.singleValueContainer()
            try container.encode("required")
        case let .function(name):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("function", forKey: .type)
            try container.encode(name, forKey: .name)
        case let .hosted(type):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(type, forKey: .type)
        case let .mcp(serverLabel, name):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("mcp", forKey: .type)
            try container.encode(serverLabel, forKey: .serverLabel)
            try container.encodeIfPresent(name, forKey: .name)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case serverLabel = "server_label"
    }
}

public struct OpenAIResponseHostedToolChoiceType: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let fileSearch = Self(rawValue: "file_search")
    public static let codeInterpreter = Self(rawValue: "code_interpreter")
    public static let imageGeneration = Self(rawValue: "image_generation")
}

public struct OpenAIResponseTextConfig: Encodable, Sendable, Equatable {
    public let format: OpenAIResponseTextFormat?
    public let verbosity: OpenAIResponseTextVerbosity?

    public init(format: OpenAIResponseTextFormat? = nil, verbosity: OpenAIResponseTextVerbosity? = nil) {
        self.format = format
        self.verbosity = verbosity
    }
}

public enum OpenAIResponseTextFormat: Encodable, Sendable, Equatable {
    case text
    case jsonObject
    case jsonSchema(name: String, schema: OpenAIJSONSchema, description: String? = nil, strict: Bool? = nil)

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text:
            try container.encode("text", forKey: .type)
        case .jsonObject:
            try container.encode("json_object", forKey: .type)
        case let .jsonSchema(name, schema, description, strict):
            try container.encode("json_schema", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(schema, forKey: .schema)
            try container.encodeIfPresent(description, forKey: .description)
            try container.encodeIfPresent(strict, forKey: .strict)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case schema
        case description
        case strict
    }
}

public struct OpenAIResponseTextVerbosity: RawRepresentable, Encodable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let low = Self(rawValue: "low")
    public static let medium = Self(rawValue: "medium")
    public static let high = Self(rawValue: "high")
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

    public var functionCalls: [OpenAIResponseOutputItem] {
        output?.filter { item in
            item.type == "function_call" && item.callID != nil && item.name != nil && item.arguments != nil
        } ?? []
    }

    public var fileSearchCalls: [OpenAIResponseOutputItem] {
        output?.filter { item in
            item.type == "file_search_call"
        } ?? []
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
    public let serverLabel: String?
    public let approvalRequestID: String?
    public let error: String?
    public let role: String?
    public let content: [OpenAIResponseContent]?
    public let arguments: String?
    public let callID: String?
    public let name: String?
    public let namespace: String?
    public let summary: [OpenAIResponseReasoningSummaryPart]?
    public let queries: [String]?
    public let results: [OpenAIResponseFileSearchResult]?
    public let result: String?
    public let output: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case status
        case serverLabel = "server_label"
        case approvalRequestID = "approval_request_id"
        case error
        case role
        case content
        case arguments
        case callID = "call_id"
        case name
        case namespace
        case summary
        case queries
        case results
        case result
        case output
    }
}

public struct OpenAIResponseFileSearchResult: Decodable, Sendable, Equatable {
    public let attributes: [String: OpenAIJSONValue]?
    public let fileID: String?
    public let filename: String?
    public let score: Double?
    public let text: String?

    private enum CodingKeys: String, CodingKey {
        case attributes
        case fileID = "file_id"
        case filename
        case score
        case text
    }
}

public struct OpenAIResponseContent: Decodable, Sendable, Equatable {
    public let type: String?
    public let text: String?
    public let annotations: [OpenAIResponseTextAnnotation]?
}

public struct OpenAIResponseTextAnnotation: Decodable, Sendable, Equatable {
    public let type: String?
    public let fileID: String?
    public let filename: String?
    public let index: Int?
    public let startIndex: Int?
    public let endIndex: Int?
    public let title: String?
    public let url: String?
    public let containerID: String?

    private enum CodingKeys: String, CodingKey {
        case type
        case fileID = "file_id"
        case filename
        case index
        case startIndex = "start_index"
        case endIndex = "end_index"
        case title
        case url
        case containerID = "container_id"
    }
}

public struct OpenAIResponseReasoningSummaryPart: Decodable, Sendable, Equatable {
    public let type: String?
    public let text: String?
}
