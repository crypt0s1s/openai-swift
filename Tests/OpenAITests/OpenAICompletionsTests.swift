@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAICompletionsTests {
    @Test
    func completionsCreateSendsPOSTToCompletionsWithManagedHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(completionResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.completions.create(.init(model: .gpt35TurboInstruct, prompt: .string("Hello")))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/completions")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func completionsCreateEncodesMinimalBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(completionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.completions.create(.init(model: .gpt35TurboInstruct, prompt: .string("Hello")))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "gpt-3.5-turbo-instruct")
        #expect(body["prompt"] as? String == "Hello")
        #expect(body["stream"] == nil)
        #expect(body.keys.sorted() == ["model", "prompt"])
    }

    @Test
    func completionsCreateEncodesOptionalParameters() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(completionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.completions.create(.init(
            model: .davinci002,
            prompt: .string("Hello"),
            bestOf: 3,
            echo: true,
            frequencyPenalty: 0.1,
            logitBias: ["50256": -100],
            logprobs: 5,
            maxTokens: 64,
            n: 2,
            presencePenalty: 0.2,
            seed: 1234,
            stop: .strings(["END", "STOP"]),
            streamOptions: .init(includeObfuscation: true, includeUsage: true),
            suffix: " suffix",
            temperature: 0.7,
            topP: 0.9,
            user: "user_123"
        ))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "davinci-002")
        #expect(body["best_of"] as? Int == 3)
        #expect(body["echo"] as? Bool == true)
        #expect(body["frequency_penalty"] as? Double == 0.1)
        #expect(body["logit_bias"] as? [String: Int] == ["50256": -100])
        #expect(body["logprobs"] as? Int == 5)
        #expect(body["max_tokens"] as? Int == 64)
        #expect(body["n"] as? Int == 2)
        #expect(body["presence_penalty"] as? Double == 0.2)
        #expect(body["seed"] as? Int == 1234)
        #expect(body["stop"] as? [String] == ["END", "STOP"])
        let streamOptions = try #require(body["stream_options"] as? [String: Any])
        #expect(streamOptions["include_obfuscation"] as? Bool == true)
        #expect(streamOptions["include_usage"] as? Bool == true)
        #expect(body["suffix"] as? String == " suffix")
        #expect(body["temperature"] as? Double == 0.7)
        #expect(body["top_p"] as? Double == 0.9)
        #expect(body["user"] as? String == "user_123")
        #expect(body.keys.sorted() == [
            "best_of",
            "echo",
            "frequency_penalty",
            "logit_bias",
            "logprobs",
            "max_tokens",
            "model",
            "n",
            "presence_penalty",
            "prompt",
            "seed",
            "stop",
            "stream_options",
            "suffix",
            "temperature",
            "top_p",
            "user",
        ])
    }

    @Test
    func completionPromptUnionEncodesSingleJSONValue() throws {
        let stringBody = try encodedBody(prompt: .string("Hello"))
        #expect(stringBody["prompt"] as? String == "Hello")

        let stringsBody = try encodedBody(prompt: .strings(["Hello", "World"]))
        #expect(stringsBody["prompt"] as? [String] == ["Hello", "World"])

        let tokensBody = try encodedBody(prompt: .tokens([1, 2, 3]))
        #expect(tokensBody["prompt"] as? [Int] == [1, 2, 3])

        let tokenArraysBody = try encodedBody(prompt: .tokenArrays([[1, 2], [3, 4]]))
        #expect(tokenArraysBody["prompt"] as? [[Int]] == [[1, 2], [3, 4]])
    }

    @Test
    func completionStopUnionEncodesSingleJSONValue() throws {
        let stringBody = try encodedBody(stop: .string("END"))
        #expect(stringBody["stop"] as? String == "END")

        let stringsBody = try encodedBody(stop: .strings(["END", "STOP"]))
        #expect(stringsBody["stop"] as? [String] == ["END", "STOP"])
    }

    @Test
    func completionCreateDecodesResponseWithLogprobsAndUsageDetails() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(completionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.completions.create(.init(model: .gpt35TurboInstruct, prompt: .string("Hello")))

        #expect(response.id == "cmpl_123")
        #expect(response.object == "text_completion")
        #expect(response.created == 1_713_837_200)
        #expect(response.model == "gpt-3.5-turbo-instruct")
        #expect(response.systemFingerprint == "fp_123")
        #expect(response.choices.count == 1)
        #expect(response.choices[0].finishReason == "stop")
        #expect(response.choices[0].index == 0)
        #expect(response.choices[0].text == "Hello there.")
        #expect(response.choices[0].logprobs?.textOffset == [0, 6])
        #expect(response.choices[0].logprobs?.tokenLogprobs == [-0.1, nil])
        #expect(response.choices[0].logprobs?.tokens == ["Hello", " there"])
        #expect(response.choices[0].logprobs?.topLogprobs == [["Hello": -0.1], nil])
        #expect(response.usage?.promptTokens == 3)
        #expect(response.usage?.completionTokens == 4)
        #expect(response.usage?.totalTokens == 7)
        #expect(response.usage?.completionTokensDetails?.acceptedPredictionTokens == 1)
        #expect(response.usage?.completionTokensDetails?.audioTokens == 2)
        #expect(response.usage?.completionTokensDetails?.reasoningTokens == 3)
        #expect(response.usage?.completionTokensDetails?.rejectedPredictionTokens == 4)
        #expect(response.usage?.promptTokensDetails?.audioTokens == 5)
        #expect(response.usage?.promptTokensDetails?.cachedTokens == 6)
    }

    @Test
    func completionDecodesResponseWithNullLogprobs() throws {
        let response = try JSONDecoder().decode(OpenAICompletion.self, from: completionResponseWithNullLogprobs().body)

        #expect(response.choices.count == 1)
        #expect(response.choices[0].logprobs == nil)
    }

    @Test
    func completionsCreateStreamingSendsStreamTrueAndEventStreamHeadersPreservingOptionalFields() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(streamChunk(text: "Hel").utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let chunks = try await collect(client.completions.createStreaming(.init(
            model: .gpt35TurboInstruct,
            prompt: .string("Hello"),
            bestOf: 3,
            temperature: 0.5
        )))

        #expect(chunks.count == 1)
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/completions")
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == "application/json")
        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "gpt-3.5-turbo-instruct")
        #expect(body["stream"] as? Bool == true)
        #expect(body["best_of"] as? Int == 3)
        #expect(body["temperature"] as? Double == 0.5)
        #expect(body.keys.sorted() == ["best_of", "model", "prompt", "stream", "temperature"])
    }

    @Test
    func completionsCreateStreamingDecodesChunksSkipsDoneAndIgnoresPostDone() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(streamChunk(text: "Hel").utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
            OpenAIStreamChunk(data: Data(streamChunk(text: "ignored").utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let chunks = try await collect(client.completions.createStreaming(.init(
            model: .gpt35TurboInstruct,
            prompt: .string("Hello")
        )))

        #expect(chunks.count == 1)
        #expect(chunks[0].choices[0].text == "Hel")
    }

    @Test
    func completionsCreateStreamingThrowsPublicStreamErrorForTopLevelErrorPayload() async throws {
        let transport = FakeOpenAITransport()
        let payload = Data(#"{"error":{"message":"bad stream","type":"server_error","param":null,"code":null}}"#.utf8)
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: payload),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.completions.createStreaming(.init(
                model: .gpt35TurboInstruct,
                prompt: .string("Hello")
            )))
            Issue.record("Expected stream error")
        } catch let error as OpenAICompletionStreamError {
            #expect(error.error?.message == "bad stream")
            #expect(error.error?.type == "server_error")
            #expect(error.message == "bad stream")
            #expect(error.rawJSON == payload)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func completionsCreateStreamingKeepsMalformedNonErrorJSONAsDecodingError() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"object":"not a completion"}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.completions.createStreaming(.init(
                model: .gpt35TurboInstruct,
                prompt: .string("Hello")
            )))
            Issue.record("Expected decoding error")
        } catch is DecodingError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func completionTypesAreSendable() {
        assertSendable(OpenAICompletionCreateRequest(model: .babbage002, prompt: .tokens([1, 2, 3])))
        assertSendable(OpenAICompletionPrompt.tokenArrays([[1, 2], [3, 4]]))
        assertSendable(OpenAICompletionStop.strings(["END", "STOP"]))
        assertSendable(OpenAICompletionModel.gpt35TurboInstruct)
        assertSendable(OpenAIStreamOptions(includeObfuscation: true, includeUsage: true))
        assertSendable(try! JSONDecoder().decode(OpenAICompletion.self, from: completionResponse().body))
        assertSendable(try! JSONDecoder().decode(
            OpenAICompletionChoice.self,
            from: Data(#"{"finish_reason":"stop","index":0,"text":"Hi","logprobs":null}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(
            OpenAICompletionChoiceLogprobs.self,
            from: Data(#"{"text_offset":[0],"token_logprobs":[-0.1],"tokens":["Hi"],"top_logprobs":[{"Hi":-0.1}]}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(OpenAICompletionUsage.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(
            OpenAICompletionUsageCompletionTokensDetails.self,
            from: Data(#"{"accepted_prediction_tokens":1,"audio_tokens":2,"reasoning_tokens":3,"rejected_prediction_tokens":4}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(
            OpenAICompletionUsagePromptTokensDetails.self,
            from: Data(#"{"audio_tokens":1,"cached_tokens":2}"#.utf8)
        ))
        assertSendable(OpenAICompletionStreamError(
            error: OpenAIError(message: "bad stream", type: nil, param: nil, code: nil),
            rawJSON: nil
        ))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func collect(
        _ stream: AsyncThrowingStream<OpenAICompletion, Error>
    ) async throws -> [OpenAICompletion] {
        var chunks: [OpenAICompletion] = []
        for try await chunk in stream {
            chunks.append(chunk)
        }
        return chunks
    }

    private func requestBodyObject(from transport: FakeOpenAITransport) throws -> [String: Any] {
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func encodedBody(
        prompt: OpenAICompletionPrompt = .string("Hello"),
        stop: OpenAICompletionStop? = nil
    ) throws -> [String: Any] {
        let request = OpenAICompletionCreateRequest(model: .gpt35TurboInstruct, prompt: prompt, stop: stop)
        let data = try JSONEncoder().encode(request)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func completionResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "cmpl_123",
              "object": "text_completion",
              "created": 1713837200,
              "model": "gpt-3.5-turbo-instruct",
              "choices": [
                {
                  "finish_reason": "stop",
                  "index": 0,
                  "text": "Hello there.",
                  "logprobs": {
                    "text_offset": [0, 6],
                    "token_logprobs": [-0.1, null],
                    "tokens": ["Hello", " there"],
                    "top_logprobs": [{ "Hello": -0.1 }, null]
                  }
                }
              ],
              "usage": {
                "prompt_tokens": 3,
                "completion_tokens": 4,
                "total_tokens": 7,
                "completion_tokens_details": {
                  "accepted_prediction_tokens": 1,
                  "audio_tokens": 2,
                  "reasoning_tokens": 3,
                  "rejected_prediction_tokens": 4
                },
                "prompt_tokens_details": {
                  "audio_tokens": 5,
                  "cached_tokens": 6
                }
              },
              "system_fingerprint": "fp_123"
            }
            """.utf8)
        )
    }

    private func completionResponseWithNullLogprobs() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "cmpl_123",
              "model": "gpt-3.5-turbo-instruct",
              "choices": [
                {
                  "finish_reason": "stop",
                  "index": 0,
                  "text": "Hello there.",
                  "logprobs": null
                }
              ]
            }
            """.utf8)
        )
    }

    private func streamChunk(text: String) -> String {
        """
        {
          "id": "cmpl_123",
          "object": "text_completion",
          "created": 1713837200,
          "model": "gpt-3.5-turbo-instruct",
          "choices": [
            {
              "finish_reason": null,
              "index": 0,
              "text": "\(text)",
              "logprobs": null
            }
          ],
          "usage": null,
          "system_fingerprint": "fp_123"
        }
        """
    }
}
