@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIResponseStreamAccumulatorTests {
    @Test
    func textDeltasConcatenate() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(#"{"type":"response.output_text.delta","delta":"Hel"}"#))
        try accumulator.process(event(#"{"type":"response.output_text.delta","delta":"lo"}"#))

        #expect(accumulator.outputText == "Hello")
    }

    @Test
    func completedResponseIsStored() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(#"{"type":"response.completed","response":{"id":"resp_123","status":"completed"}}"#))

        #expect(accumulator.completedResponse?.id == "resp_123")
        #expect(accumulator.completedResponse?.status == "completed")
    }

    @Test
    func outputTextFallsBackToCompletedResponseTextWhenNoDeltasWereSeen() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.completed","response":{"id":"resp_123","output_text":"Completed text."}}"#
        ))

        #expect(accumulator.outputText == "Completed text.")
    }

    @Test
    func functionCallArgumentsAssembleFromDeltaPlusDone() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(#"{"type":"response.function_call_arguments.delta","output_index":0,"delta":"{\"city\""}"#))
        try accumulator.process(event(#"{"type":"response.function_call_arguments.delta","output_index":0,"delta":":\"Syd"}"#))
        try accumulator.process(event(#"{"type":"response.function_call_arguments.done","output_index":0,"arguments":"{\"city\":\"Sydney\"}","name":"lookup_weather"}"#))

        let call = try #require(accumulator.functionCalls.first)
        #expect(call.arguments == #"{"city":"Sydney"}"#)
        #expect(call.name == "lookup_weather")
        #expect(call.outputIndex == 0)
    }

    @Test
    func outputItemAddedSeedsMetadata() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.output_item.added","output_index":1,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"{}","status":"in_progress","namespace":"weather"}}"#
        ))

        let call = try #require(accumulator.functionCalls.first)
        #expect(call.id == "fc_123")
        #expect(call.callID == "call_123")
        #expect(call.name == "lookup_weather")
        #expect(call.arguments == "{}")
        #expect(call.status == "in_progress")
        #expect(call.namespace == "weather")
        #expect(call.outputIndex == 1)
    }

    @Test
    func outputItemDoneIsAuthoritativeForFinalArgumentsAndStatus() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.output_item.added","output_index":0,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"{\"city\":\"Syd\"}","status":"in_progress"}}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.output_item.done","output_index":0,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"{\"city\":\"Sydney\"}","status":"completed","namespace":"weather"}}"#
        ))

        let call = try #require(accumulator.functionCalls.first)
        #expect(call.arguments == #"{"city":"Sydney"}"#)
        #expect(call.status == "completed")
        #expect(call.namespace == "weather")
    }

    @Test
    func functionCallArgumentsDeltaMatchesItemBufferByOutputIndex() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.output_item.added","output_index":0,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"","status":"in_progress"}}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.delta","output_index":0,"delta":"{\"city\":\"Syd"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.done","output_index":0,"arguments":"{\"city\":\"Sydney\"}"}"#
        ))

        #expect(accumulator.functionCalls.count == 1)
        let call = try #require(accumulator.functionCalls.first)
        #expect(call.id == "fc_123")
        #expect(call.callID == "call_123")
        #expect(call.name == "lookup_weather")
        #expect(call.arguments == #"{"city":"Sydney"}"#)
        #expect(call.status == "in_progress")
        #expect(call.outputIndex == 0)
    }

    @Test
    func outputItemDoneEnrichesDeltaBufferByOutputIndex() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.delta","output_index":2,"delta":"{\"city\":\"Syd"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.done","output_index":2,"arguments":"{\"city\":\"Sydney\"}"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.output_item.done","output_index":2,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"{\"city\":\"Sydney\"}","status":"completed"}}"#
        ))

        #expect(accumulator.functionCalls.count == 1)
        let call = try #require(accumulator.functionCalls.first)
        #expect(call.id == "fc_123")
        #expect(call.callID == "call_123")
        #expect(call.name == "lookup_weather")
        #expect(call.arguments == #"{"city":"Sydney"}"#)
        #expect(call.status == "completed")
        #expect(call.outputIndex == 2)
    }

    @Test
    func parallelFunctionCallsKeyedByOutputIndexRemainDistinct() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.delta","output_index":0,"delta":"{\"city\":\"Syd"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.delta","output_index":1,"delta":"{\"city\":\"Mel"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.done","output_index":0,"arguments":"{\"city\":\"Sydney\"}"}"#
        ))
        try accumulator.process(event(
            #"{"type":"response.function_call_arguments.done","output_index":1,"arguments":"{\"city\":\"Melbourne\"}"}"#
        ))

        #expect(accumulator.functionCalls.count == 2)
        #expect(accumulator.functionCalls.map(\.outputIndex) == [0, 1])
        #expect(accumulator.functionCalls.map(\.arguments) == [#"{"city":"Sydney"}"#, #"{"city":"Melbourne"}"#])
    }

    @Test
    func responseCompletedMergesFinalFunctionCallsAndPreservesOutputOrderAndIndex() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(
            #"{"type":"response.output_item.added","output_index":0,"item":{"id":"fc_streamed","type":"function_call","call_id":"call_streamed","name":"streamed","arguments":"{}","status":"in_progress"}}"#
        ))
        try accumulator.process(event("""
        {
          "type": "response.completed",
          "response": {
            "id": "resp_123",
            "output": [
              {"id":"msg_123","type":"message","content":[{"type":"output_text","text":"done"}]},
              {"id":"fc_first","type":"function_call","call_id":"call_first","name":"first","arguments":"{\\"n\\":1}","status":"completed"},
              {"id":"fc_second","type":"function_call","call_id":"call_second","name":"second","arguments":"{\\"n\\":2}","status":"completed","namespace":"math"}
            ]
          }
        }
        """))

        #expect(accumulator.functionCalls.map(\.id) == ["fc_first", "fc_second"])
        #expect(accumulator.functionCalls.map(\.outputIndex) == [1, 2])
        #expect(accumulator.functionCalls.map(\.arguments) == [#"{"n":1}"#, #"{"n":2}"#])
    }

    @Test
    func unknownEventIsIgnored() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        try accumulator.process(event(#"{"type":"response.unknown","delta":"ignored"}"#))

        #expect(accumulator.outputText == "")
        #expect(accumulator.functionCalls.isEmpty)
        #expect(accumulator.completedResponse == nil)
    }

    @Test
    func manualErrorEventPassedToProcessThrowsStreamError() throws {
        var accumulator = OpenAIResponseStreamAccumulator()

        do {
            try accumulator.process(event(
                #"{"type":"error","error":{"message":"bad stream","type":"server_error","param":null,"code":"x"}}"#
            ))
            Issue.record("Expected stream error")
        } catch let error as OpenAIResponseStreamError {
            #expect(error.event.type == "error")
            #expect(error.message == "bad stream")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func staticAccumulateWorksWithCreateStreamingAndFakeTransport() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"Hel"}"#.utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"lo"}"#.utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.function_call_arguments.delta","output_index":1,"delta":"{\"city\""}"#.utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.function_call_arguments.done","output_index":1,"arguments":"{\"city\":\"Sydney\"}","name":"lookup_weather"}"#.utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.completed","response":{"id":"resp_123","status":"completed"}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let accumulator = try await OpenAIResponseStreamAccumulator.accumulate(
            client.responses.createStreaming(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
        )

        #expect(accumulator.outputText == "Hello")
        #expect(accumulator.completedResponse?.id == "resp_123")
        let call = try #require(accumulator.functionCalls.first)
        #expect(call.name == "lookup_weather")
        #expect(call.arguments == #"{"city":"Sydney"}"#)
        #expect(call.outputIndex == 1)
    }

    private func event(_ json: String) throws -> OpenAIResponseStreamEvent {
        try JSONDecoder().decode(OpenAIResponseStreamEvent.self, from: Data(json.utf8))
    }
}
