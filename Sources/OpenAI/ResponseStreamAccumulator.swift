import Foundation

public struct OpenAIResponseStreamAccumulator: Sendable, Equatable {
    private var outputTextDeltas: [String]
    private var functionCallBuffers: [FunctionCallBuffer]

    public var outputText: String {
        if !outputTextDeltas.isEmpty {
            return outputTextDeltas.joined()
        }

        return completedResponse?.outputText ?? ""
    }

    public private(set) var completedResponse: OpenAIResponse?

    public var functionCalls: [OpenAIResponseStreamFunctionCall] {
        functionCallBuffers.map(\.functionCall)
    }

    public init() {
        outputTextDeltas = []
        completedResponse = nil
        functionCallBuffers = []
    }

    public mutating func process(_ event: OpenAIResponseStreamEvent) throws {
        if event.type == "error" || event.error != nil {
            throw OpenAIResponseStreamError(event: event)
        }

        switch event.type {
        case "response.output_text.delta":
            if let delta = event.delta ?? event.text {
                outputTextDeltas.append(delta)
            }
        case "response.function_call_arguments.delta":
            appendFunctionCallDelta(event)
        case "response.function_call_arguments.done":
            finishFunctionCallArguments(event)
        case "response.output_item.added":
            upsertFunctionCallItem(event, authoritative: false)
        case "response.output_item.done":
            upsertFunctionCallItem(event, authoritative: true)
        case "response.completed":
            completedResponse = event.response
            mergeCompletedResponse(event.response)
        default:
            break
        }
    }

    public static func accumulate<Events: AsyncSequence>(
        _ events: Events
    ) async throws -> OpenAIResponseStreamAccumulator where Events.Element == OpenAIResponseStreamEvent {
        var accumulator = OpenAIResponseStreamAccumulator()
        for try await event in events {
            try accumulator.process(event)
        }
        return accumulator
    }

    private mutating func appendFunctionCallDelta(_ event: OpenAIResponseStreamEvent) {
        let index = indexForFunctionCallEvent(event)
        if let delta = event.delta ?? event.arguments {
            functionCallBuffers[index].arguments += delta
        }
        functionCallBuffers[index].merge(event: event, authoritative: false)
    }

    private mutating func finishFunctionCallArguments(_ event: OpenAIResponseStreamEvent) {
        let index = indexForFunctionCallEvent(event)
        if let arguments = event.arguments {
            functionCallBuffers[index].arguments = arguments
        }
        functionCallBuffers[index].merge(event: event, authoritative: true)
    }

    private mutating func upsertFunctionCallItem(_ event: OpenAIResponseStreamEvent, authoritative: Bool) {
        guard event.item?.type == "function_call" else {
            return
        }

        let index = indexForFunctionCallEvent(event)
        functionCallBuffers[index].merge(event: event, authoritative: authoritative)
    }

    private mutating func mergeCompletedResponse(_ response: OpenAIResponse?) {
        guard let output = response?.output else {
            return
        }

        let completedCalls = output.enumerated().compactMap { offset, item -> FunctionCallBuffer? in
            guard item.type == "function_call" else {
                return nil
            }

            return FunctionCallBuffer(item: item, outputIndex: offset)
        }

        if !completedCalls.isEmpty {
            functionCallBuffers = completedCalls
        }
    }

    private mutating func indexForFunctionCallEvent(_ event: OpenAIResponseStreamEvent) -> Int {
        if let index = functionCallBuffers.firstIndex(where: { $0.matches(event: event) }) {
            return index
        }

        if !event.hasFunctionCallIdentity {
            let activeIndexes = functionCallBuffers.indices.filter { functionCallBuffers[$0].isActive }
            if activeIndexes.count == 1 {
                return activeIndexes[0]
            }

            if let fallbackIndex = functionCallBuffers.firstIndex(where: { !$0.hasIdentity }) {
                return fallbackIndex
            }
        }

        let buffer = FunctionCallBuffer(event: event)
        functionCallBuffers.append(buffer)
        return functionCallBuffers.index(before: functionCallBuffers.endIndex)
    }
}

public struct OpenAIResponseStreamFunctionCall: Sendable, Equatable {
    public let id: String?
    public let callID: String?
    public let name: String?
    public let arguments: String
    public let status: String?
    public let namespace: String?
    public let outputIndex: Int?
}

private struct FunctionCallBuffer: Sendable, Equatable {
    var id: String?
    var callID: String?
    var name: String?
    var arguments: String
    var status: String?
    var namespace: String?
    var outputIndex: Int?

    var isActive: Bool {
        status != "completed"
    }

    var functionCall: OpenAIResponseStreamFunctionCall {
        OpenAIResponseStreamFunctionCall(
            id: id,
            callID: callID,
            name: name,
            arguments: arguments,
            status: status,
            namespace: namespace,
            outputIndex: outputIndex
        )
    }

    var hasIdentity: Bool {
        id != nil || callID != nil || outputIndex != nil
    }

    init(event: OpenAIResponseStreamEvent) {
        id = event.item?.id ?? event.itemID
        callID = event.item?.callID
        name = event.item?.name ?? event.name
        arguments = event.item?.arguments ?? ""
        status = event.item?.status
        namespace = event.item?.namespace
        outputIndex = event.outputIndex
    }

    init(item: OpenAIResponseOutputItem, outputIndex: Int) {
        id = item.id
        callID = item.callID
        name = item.name
        arguments = item.arguments ?? ""
        status = item.status
        namespace = item.namespace
        self.outputIndex = outputIndex
    }

    func matches(event: OpenAIResponseStreamEvent) -> Bool {
        let eventID = event.item?.id ?? event.itemID
        let eventCallID = event.item?.callID
        let eventOutputIndex = event.outputIndex

        return (id != nil && id == eventID)
            || (callID != nil && callID == eventCallID)
            || (outputIndex != nil && outputIndex == eventOutputIndex)
    }

    mutating func merge(event: OpenAIResponseStreamEvent, authoritative: Bool) {
        merge(
            id: event.item?.id ?? event.itemID,
            callID: event.item?.callID,
            name: event.item?.name ?? event.name,
            arguments: event.item?.arguments,
            status: event.item?.status,
            namespace: event.item?.namespace,
            outputIndex: event.outputIndex,
            authoritative: authoritative
        )
    }

    private mutating func merge(
        id: String?,
        callID: String?,
        name: String?,
        arguments: String?,
        status: String?,
        namespace: String?,
        outputIndex: Int?,
        authoritative: Bool
    ) {
        self.id = merged(current: self.id, incoming: id, authoritative: authoritative)
        self.callID = merged(current: self.callID, incoming: callID, authoritative: authoritative)
        self.name = merged(current: self.name, incoming: name, authoritative: authoritative)
        if let arguments {
            self.arguments = authoritative || self.arguments.isEmpty ? arguments : self.arguments
        }
        self.status = merged(current: self.status, incoming: status, authoritative: authoritative)
        self.namespace = merged(current: self.namespace, incoming: namespace, authoritative: authoritative)
        self.outputIndex = merged(current: self.outputIndex, incoming: outputIndex, authoritative: authoritative)
    }

    private func merged<Value>(current: Value?, incoming: Value?, authoritative: Bool) -> Value? {
        if authoritative {
            return incoming ?? current
        }

        return current ?? incoming
    }
}

private extension OpenAIResponseStreamEvent {
    var hasFunctionCallIdentity: Bool {
        item?.id != nil || itemID != nil || item?.callID != nil || outputIndex != nil
    }
}
