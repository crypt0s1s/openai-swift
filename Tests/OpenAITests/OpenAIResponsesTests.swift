@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIResponsesTests {
    @Test
    func responsesCreateSendsPOSTToResponsesWithManagedHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func responsesCreateEncodesMinimalStringInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["model"] as? String == "gpt-4.1-mini")
        #expect(object?["input"] as? String == "Hello")
        #expect(object?.keys.sorted() == ["input", "model"])
    }

    @Test
    func responsesCreateStreamingSendsStreamTrueAndEventStreamHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.completed","response":{"id":"resp_123"}}"#.utf8)),
        ])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", requestTimeout: 10),
            transport: transport
        )

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        #expect(events.count == 1)
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["model"] as? String == "gpt-4.1-mini")
        #expect(object?["input"] as? String == "Hello")
        #expect(object?["stream"] as? Bool == true)
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["X-Stainless-Retry-Count"] == "0")
        #expect(request.headers["X-Stainless-Timeout"] == "10")
        #expect(request.timeout == 10)
    }

    @Test
    func responsesCreateNonStreamingBodyStillOmitsStream() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["stream"] == nil)
    }

    @Test
    func responsesCreateStreamingDecodesFakeTransportChunksAndSkipsDone() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"ignored"}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        #expect(events.map(\.delta) == ["Hel"])
        #expect(events.first?.sequenceNumber == 1)
        #expect(events.first?.rawJSON == Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8))
    }

    @Test
    func responseStreamEventDecodedDirectlyHasNoRawJSON() throws {
        let event = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)
        )

        #expect(event.type == "response.output_text.delta")
        #expect(event.delta == "Hel")
        #expect(event.rawJSON == nil)
    }

    @Test
    func responsesCreateStreamingThrowsPublicStreamErrorForErrorEvent() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"error","error":{"message":"bad stream","type":"server_error","param":null,"code":"x"}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected stream error")
        } catch let error as OpenAIResponseStreamError {
            #expect(error.event.type == "error")
            #expect(error.error?.message == "bad stream")
            #expect(error.message == "bad stream")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateStreamingThrowsPublicStreamErrorForTopLevelErrorPayload() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"error":{"message":"bad top","type":"server_error","param":null,"code":null}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected stream error")
        } catch let error as OpenAIResponseStreamError {
            #expect(error.event.type == "error")
            #expect(error.error?.message == "bad top")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateStreamingThrowsMalformedJSON() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data("{".utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected decoding error")
        } catch is DecodingError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesGetSendsGETToResponseIDWithNilBodyAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse(id: "resp_get"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.get("resp_get")

        #expect(response.id == "resp_get")
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_get")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesGetEncodesGoCompatibleQueryParameters() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.get("resp_123", query: OpenAIResponseGetRequest(
            include: [
                .fileSearchCallResults,
                .webSearchCallActionSources,
                "future_include.value",
            ],
            includeObfuscation: false,
            startingAfter: 9_223_372_036_854_775_807
        ))

        let request = try #require(transport.requests.first)
        let url = request.url.absoluteString
        #expect(url.hasPrefix("https://api.openai.com/v1/responses/resp_123?"))
        #expect(url.contains("include%5B%5D=file_search_call.results"))
        #expect(url.contains("include%5B%5D=web_search_call.action.sources"))
        #expect(url.contains("include%5B%5D=future_include.value"))
        #expect(url.contains("include_obfuscation=false"))
        #expect(url.contains("starting_after=9223372036854775807"))
    }

    @Test
    func responsesGetEscapesResponseIDAsSinglePathSegment() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = ["resp/with/slash", "resp with space", "resp?query", "resp%percent"]

        for id in ids {
            transport.enqueueResponse(successResponse(id: id))
            _ = try await client.responses.get(id)
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/responses/resp%2Fwith%2Fslash",
            "https://api.openai.com/v1/responses/resp%20with%20space",
            "https://api.openai.com/v1/responses/resp%3Fquery",
            "https://api.openai.com/v1/responses/resp%25percent",
        ])
    }

    @Test
    func responsesGetStreamingSendsGETQueryEventStreamHeadersAndDecodesEvents() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.getStreaming(
            "resp_123",
            query: OpenAIResponseGetRequest(include: [.messageOutputTextLogprobs], includeObfuscation: true)
        ))

        #expect(events.map(\.delta) == ["Hel"])
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == nil)
        let url = request.url.absoluteString
        #expect(url.hasPrefix("https://api.openai.com/v1/responses/resp_123?"))
        #expect(url.contains("include%5B%5D=message.output_text.logprobs"))
        #expect(url.contains("include_obfuscation=true"))
        #expect(url.contains("stream=true"))
    }

    @Test
    func responsesCancelSendsPOSTToCancelWithNilBodyAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse(id: "resp_cancelled"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.cancel("resp_cancelled")

        #expect(response.id == "resp_cancelled")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_cancelled/cancel")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesDeleteSendsDELETEWithNilBodyAndWildcardAccept() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(statusCode: 204, headers: [:], body: Data()))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        try await client.responses.delete("resp_delete")

        let request = try #require(transport.requests.first)
        #expect(request.method == "DELETE")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_delete")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "*/*")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesLifecycleEmptyResponseIDFailsBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingResponseID {
            _ = try await client.responses.get("")
        }
        await expectMissingResponseID {
            _ = try await client.responses.cancel("")
        }
        await expectMissingResponseID {
            try await client.responses.delete("")
        }
        await expectMissingResponseID {
            _ = try await collect(client.responses.getStreaming(""))
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func responsesCreateStreamingPropagatesStreamingStatusError() async throws {
        let response = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["X-Request-ID": "req_stream"],
            body: Data(#"{"error":{"message":"rate limited","type":"rate_limit_error","param":null,"code":null}}"#.utf8)
        )
        let transport = FakeOpenAITransport()
        transport.enqueueStreamError(OpenAIAPIStatusError.make(from: response))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 429)
            #expect(error.requestID == "req_stream")
            #expect(error.error?.message == "rate limited")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateEncodesMessageArrayInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: [
                OpenAIResponseInputMessage(role: "system", content: "Be concise."),
                OpenAIResponseInputMessage(role: "user", content: "Hello"),
            ]
        ))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let input = try #require(object?["input"] as? [[String: Any]])
        #expect(input.count == 2)
        #expect(input[0]["role"] as? String == "system")
        #expect(input[0]["content"] as? String == "Be concise.")
        #expect(input[1]["role"] as? String == "user")
        #expect(input[1]["content"] as? String == "Hello")
    }

    @Test
    func responsesCreateDecodesRealisticFixtureWithExtraFields() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(realisticResponseFixture.utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        #expect(response.id == "resp_123")
        #expect(response.object == "response")
        #expect(response.createdAt == 1_713_837_200)
        #expect(response.status == "completed")
        #expect(response.model == "gpt-4.1-mini")
        #expect(response.output?.first?.id == "msg_123")
        #expect(response.output?.first?.type == "message")
        #expect(response.output?.first?.status == "completed")
        #expect(response.output?.first?.role == "assistant")
        #expect(response.outputText == "Hello there.")
        #expect(response.usage == OpenAIResponseUsage(inputTokens: 3, outputTokens: 4, totalTokens: 7))
    }

    @Test
    func outputTextDecodesTopLevelOutputTextAndPrefersIt() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output_text": "Top-level text.",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Nested text." }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == "Top-level text.")
    }

    @Test
    func outputTextFallsBackToJoinedOutputTextPartsInOrder() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "refusal", "text": "ignored" },
                { "type": "output_text", "text": " there" }
              ]
            },
            {
              "content": [
                { "type": "output_text", "text": "." }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == "Hello there.")
    }

    @Test
    func outputTextReturnsNilWhenTopLevelAndNestedOutputTextAreAbsent() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "content": [
                { "type": "refusal", "text": "ignored" },
                { "type": "mystery" }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == nil)
    }

    @Test
    func responsesWithEquivalentPublicOutputTextCompareEqual() throws {
        let topLevelOutputText = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "output_text": "Hello there.",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "output_text", "text": " there." }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """.utf8))
        let nestedOutputText = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "output_text", "text": " there." }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """.utf8))

        #expect(topLevelOutputText.outputText == nestedOutputText.outputText)
        #expect(topLevelOutputText == nestedOutputText)
    }

    @Test
    func unknownOutputItemsAndRefusalContentDecodeAndAreIgnoredByOutputText() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "type": "unknown_tool_call",
              "unexpected": true
            },
            {
              "type": "message",
              "content": [
                { "type": "refusal", "refusal": "No." },
                { "type": "mystery", "text": "ignored" }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.output?.count == 2)
        #expect(response.outputText == nil)
    }

    @Test
    func responsesCreatePropagatesStatusErrorsWithRequestID() async throws {
        let body = Data(#"{"error":{"message":"bad request","type":"invalid_request_error","param":"input","code":"bad_input"}}"#.utf8)
        let response = OpenAIHTTPResponse(
            statusCode: 400,
            headers: ["X-Request-ID": "req_123"],
            body: body
        )
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 400)
            #expect(error.response == response)
            #expect(error.requestID == "req_123")
            #expect(error.error == OpenAIError(
                message: "bad request",
                type: "invalid_request_error",
                param: "input",
                code: "bad_input"
            ))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreatePropagatesTransportErrors() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueError(CancellationError())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
            Issue.record("Expected transport error")
        } catch is CancellationError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responseTypesAreSendable() {
        assertSendable(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
        assertSendable(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: [
            OpenAIResponseInputMessage(role: "user", content: "Hello"),
        ]))
        assertSendable(OpenAIResponseInput.text("Hello"))
        assertSendable(OpenAIResponseInput.messages([OpenAIResponseInputMessage(role: "user", content: "Hello")]))
        assertSendable(OpenAIResponseInputMessage(role: "user", content: "Hello"))
        assertSendable(OpenAIResponseGetRequest(
            include: [.reasoningEncryptedContent],
            includeObfuscation: true,
            startingAfter: 0
        ))
        assertSendable(OpenAIResponseIncludable.codeInterpreterCallOutputs)
        assertSendable(OpenAIResponseError.missingResponseID)
        assertSendable(try! JSONDecoder().decode(OpenAIResponse.self, from: Data(#"{"id":"resp_123"}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseUsage.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseOutputItem.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseContent.self, from: Data(#"{}"#.utf8)))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func collect(
        _ stream: AsyncThrowingStream<OpenAIResponseStreamEvent, Error>
    ) async throws -> [OpenAIResponseStreamEvent] {
        var events: [OpenAIResponseStreamEvent] = []
        for try await event in stream {
            events.append(event)
        }
        return events
    }

    private func expectMissingResponseID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing response ID")
        } catch OpenAIResponseError.missingResponseID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func successResponse(id: String = "resp_123") -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"{"id":"\#(id)","status":"completed"}"#.utf8)
        )
    }

    private var realisticResponseFixture: String {
        """
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "parallel_tool_calls": true,
          "output": [
            {
              "id": "msg_123",
              "type": "message",
              "status": "completed",
              "role": "assistant",
              "unrelated": { "ignored": true },
              "content": [
                {
                  "type": "output_text",
                  "text": "Hello there.",
                  "annotations": []
                }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """
    }
}
