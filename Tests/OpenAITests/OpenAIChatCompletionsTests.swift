@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIChatCompletionsTests {
    @Test
    func chatCompletionsCreateSendsPOSTToChatCompletionsWithManagedHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.chatCompletions.create(.init(model: .gpt4oMini, messages: [.user("Hello")]))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func chatCompletionsCreateEncodesMinimalBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.create(.init(model: .gpt4oMini, messages: [.user("Hello")]))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "gpt-4o-mini")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
        #expect(messages[0]["content"] as? String == "Hello")
        #expect(body["stream"] == nil)
        #expect(body.keys.sorted() == ["messages", "model"])
    }

    @Test
    func chatCompletionsCreateEncodesOptionalParameters() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.create(.init(
            model: .gpt41,
            messages: [.user("Hello")],
            maxTokens: 128,
            maxCompletionTokens: 256,
            temperature: 0.25
        ))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "gpt-4.1")
        #expect(body["max_tokens"] as? Int == 128)
        #expect(body["max_completion_tokens"] as? Int == 256)
        #expect(body["temperature"] as? Double == 0.25)
        #expect(body.keys.sorted() == ["max_completion_tokens", "max_tokens", "messages", "model", "temperature"])
    }

    @Test
    func chatCompletionsEncodesRoleMessageFactories() throws {
        let request = OpenAIChatCompletionCreateRequest(model: .gpt4o, messages: [
            .system("System", name: "sys"),
            .developer("Developer", name: "dev"),
            .user("User", name: "usr"),
            .assistant("Assistant", name: "asst"),
            .assistant(refusal: "No."),
            .tool("Tool result", toolCallID: "call_123"),
        ])

        let data = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let messages = try #require(object["messages"] as? [[String: Any]])

        #expect(messages.map { $0["role"] as? String } == [
            "system",
            "developer",
            "user",
            "assistant",
            "assistant",
            "tool",
        ])
        #expect(messages[0]["content"] as? String == "System")
        #expect(messages[0]["name"] as? String == "sys")
        #expect(messages[1]["content"] as? String == "Developer")
        #expect(messages[1]["name"] as? String == "dev")
        #expect(messages[2]["content"] as? String == "User")
        #expect(messages[2]["name"] as? String == "usr")
        #expect(messages[3]["content"] as? String == "Assistant")
        #expect(messages[3]["name"] as? String == "asst")
        #expect(messages[4]["refusal"] as? String == "No.")
        #expect(messages[5]["content"] as? String == "Tool result")
        #expect(messages[5]["tool_call_id"] as? String == "call_123")
    }

    @Test
    func chatCompletionsCreateDecodesResponse() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.chatCompletions.create(.init(model: .gpt4oMini, messages: [.user("Hello")]))

        #expect(response.id == "chatcmpl_123")
        #expect(response.object == "chat.completion")
        #expect(response.created == 1_713_837_200)
        #expect(response.model == "gpt-4o-mini")
        #expect(response.choices.count == 2)
        #expect(response.choices[0].index == 0)
        #expect(response.choices[0].message.role == .assistant)
        #expect(response.choices[0].message.content == "Hello there.")
        #expect(response.choices[0].message.refusal == nil)
        #expect(response.choices[0].finishReason == "stop")
        #expect(response.choices[1].message.content == nil)
        #expect(response.choices[1].message.refusal == "No.")
        #expect(response.usage == OpenAIChatCompletionUsage(promptTokens: 3, completionTokens: 4, totalTokens: 7))
        #expect(response.systemFingerprint == "fp_123")
        #expect(response.serviceTier == "default")
    }

    @Test
    func chatCompletionsCreateStreamingSendsStreamTrueAndEventStreamHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(streamChunk(content: "Hel").utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let chunks = try await collect(client.chatCompletions.createStreaming(.init(
            model: .gpt4oMini,
            messages: [.user("Hello")],
            temperature: 0.5
        )))

        #expect(chunks.count == 1)
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == "application/json")
        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "gpt-4o-mini")
        #expect(body["stream"] as? Bool == true)
        #expect(body["temperature"] as? Double == 0.5)
        #expect(body.keys.sorted() == ["messages", "model", "stream", "temperature"])
    }

    @Test
    func chatCompletionsCreateStreamingDecodesChunksSkipsDoneAndIgnoresPostDone() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(streamChunk(role: "assistant", content: "Hel", refusal: "No.").utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
            OpenAIStreamChunk(data: Data(streamChunk(content: "ignored").utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let chunks = try await collect(client.chatCompletions.createStreaming(.init(
            model: .gpt4oMini,
            messages: [.user("Hello")]
        )))

        #expect(chunks.count == 1)
        #expect(chunks[0].choices[0].delta.role == .assistant)
        #expect(chunks[0].choices[0].delta.content == "Hel")
        #expect(chunks[0].choices[0].delta.refusal == "No.")
    }

    @Test
    func chatCompletionsCreateStreamingDecodesTerminalUsageChunk() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data("""
            {
              "id": "chatcmpl_123",
              "object": "chat.completion.chunk",
              "created": 1713837200,
              "model": "gpt-4o-mini",
              "choices": [],
              "usage": { "prompt_tokens": 3, "completion_tokens": 4, "total_tokens": 7 },
              "system_fingerprint": "fp_123",
              "service_tier": "default"
            }
            """.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let chunks = try await collect(client.chatCompletions.createStreaming(.init(
            model: .gpt4oMini,
            messages: [.user("Hello")]
        )))

        #expect(chunks.count == 1)
        #expect(chunks[0].choices.isEmpty)
        #expect(chunks[0].usage == OpenAIChatCompletionUsage(promptTokens: 3, completionTokens: 4, totalTokens: 7))
        #expect(chunks[0].systemFingerprint == "fp_123")
        #expect(chunks[0].serviceTier == "default")
    }

    @Test
    func chatCompletionsCreateStreamingThrowsMalformedJSON() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data("{".utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.chatCompletions.createStreaming(.init(
                model: .gpt4oMini,
                messages: [.user("Hello")]
            )))
            Issue.record("Expected decoding error")
        } catch is DecodingError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func chatCompletionsCreateStreamingThrowsPublicStreamErrorForTopLevelErrorPayload() async throws {
        let transport = FakeOpenAITransport()
        let payload = Data(#"{"error":{"message":"bad stream","type":"server_error","param":null,"code":null}}"#.utf8)
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: payload),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.chatCompletions.createStreaming(.init(
                model: .gpt4oMini,
                messages: [.user("Hello")]
            )))
            Issue.record("Expected stream error")
        } catch let error as OpenAIChatCompletionStreamError {
            #expect(error.error?.message == "bad stream")
            #expect(error.error?.type == "server_error")
            #expect(error.message == "bad stream")
            #expect(error.rawJSON == payload)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func chatCompletionsCreateStreamingKeepsMalformedNonErrorJSONAsDecodingError() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"object":"not a chunk"}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.chatCompletions.createStreaming(.init(
                model: .gpt4oMini,
                messages: [.user("Hello")]
            )))
            Issue.record("Expected decoding error")
        } catch is DecodingError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func chatCompletionsGetSendsGETPathAndDecodesCompletion() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let completion = try await client.chatCompletions.get("chatcmpl_123")

        #expect(completion.id == "chatcmpl_123")
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions/chatcmpl_123")
        #expect(request.body == nil)
    }

    @Test
    func chatCompletionsGetPathEncodesComplexCompletionIDAsOneSegment() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.get("chatcmpl/a?b#c%d")

        let request = try #require(transport.requests.first)
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions/chatcmpl%2Fa%3Fb%23c%25d")
    }

    @Test
    func chatCompletionsRejectEmptyCompletionIDBeforeSending() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingCompletionID {
            _ = try await client.chatCompletions.get("")
        }
        await expectMissingCompletionID {
            _ = try await client.chatCompletions.update("", .init(metadata: ["env": "test"]))
        }
        await expectMissingCompletionID {
            _ = try await client.chatCompletions.delete("")
        }
        await expectMissingCompletionID {
            _ = try await client.chatCompletions.messages.list("")
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func chatCompletionsUpdateSendsPOSTPathAndMetadataBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.update("chatcmpl_123", .init(metadata: ["env": "test", "team": "agents"]))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions/chatcmpl_123")
        let body = try requestBodyObject(from: transport)
        #expect(body["metadata"] as? [String: String] == ["env": "test", "team": "agents"])
    }

    @Test
    func chatCompletionsListDefaultSendsGETWithoutQueryOrBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.list()

        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.body == nil)
    }

    @Test
    func chatCompletionsListEncodesQueryWithDeterministicMetadataOrdering() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.list(.init(
            after: "chatcmpl_before",
            limit: 20,
            model: "gpt-4o-mini",
            metadata: ["zeta": "last", "alpha": "first"],
            order: .desc
        ))

        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions?after=chatcmpl_before&limit=20&model=gpt-4o-mini&metadata%5Balpha%5D=first&metadata%5Bzeta%5D=last&order=desc")
        #expect(request.body == nil)
    }

    @Test
    func chatCompletionsDeleteSendsDELETEPathAndDecodesDeletedObject() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionDeletedResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let deleted = try await client.chatCompletions.delete("chatcmpl_123")

        #expect(deleted == OpenAIChatCompletionDeleted(id: "chatcmpl_123", deleted: true, object: "chat.completion.deleted"))
        let request = try #require(transport.requests.first)
        #expect(request.method == "DELETE")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions/chatcmpl_123")
        #expect(request.body == nil)
    }

    @Test
    func chatCompletionMessagesListSendsGETMessagesPathAndQuery() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(chatCompletionMessageListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.chatCompletions.messages.list(
            "chatcmpl/a?b#c%d",
            query: .init(after: "msg_001", limit: 10, order: .asc)
        )

        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/chat/completions/chatcmpl%2Fa%3Fb%23c%25d/messages?after=msg_001&limit=10&order=asc")
        #expect(request.body == nil)
    }

    @Test
    func chatCompletionListDecodesCursorShape() throws {
        let list = try JSONDecoder().decode(OpenAIChatCompletionList.self, from: chatCompletionListResponse().body)

        #expect(list.object == "list")
        #expect(list.data.map(\.id) == ["chatcmpl_123"])
        #expect(list.firstID == "chatcmpl_123")
        #expect(list.lastID == "chatcmpl_123")
        #expect(list.hasMore == false)
    }

    @Test
    func chatCompletionListsDecodeWhenObjectIsAbsent() throws {
        let completionList = try JSONDecoder().decode(
            OpenAIChatCompletionList.self,
            from: chatCompletionListResponseWithoutObject().body
        )
        let messageList = try JSONDecoder().decode(
            OpenAIChatCompletionMessageList.self,
            from: chatCompletionMessageListResponseWithoutObject().body
        )

        #expect(completionList.object == nil)
        #expect(completionList.hasMore == nil)
        #expect(completionList.data.map(\.id) == ["chatcmpl_123"])
        #expect(messageList.object == nil)
        #expect(messageList.hasMore == nil)
        #expect(messageList.data.map(\.id) == ["msg_001"])
    }

    @Test
    func chatCompletionDeletedDecodesDeletedObject() throws {
        let deleted = try JSONDecoder().decode(OpenAIChatCompletionDeleted.self, from: chatCompletionDeletedResponse().body)

        #expect(deleted.id == "chatcmpl_123")
        #expect(deleted.deleted == true)
        #expect(deleted.object == "chat.completion.deleted")
    }

    @Test
    func chatCompletionMessageListDecodesStoredMessagesAndContentParts() throws {
        let list = try JSONDecoder().decode(OpenAIChatCompletionMessageList.self, from: chatCompletionMessageListResponse().body)

        #expect(list.object == "list")
        #expect(list.firstID == "msg_001")
        #expect(list.lastID == "msg_002")
        #expect(list.hasMore == true)
        #expect(list.data.count == 2)
        #expect(list.data[0].id == "msg_001")
        #expect(list.data[0].role == .user)
        #expect(list.data[0].content == "Look at this")
        #expect(list.data[0].name == "tester")
        #expect(list.data[0].toolCallID == nil)
        #expect(list.data[0].refusal == nil)
        #expect(list.data[0].contentParts?[0].type == "text")
        #expect(list.data[0].contentParts?[0].text == "Look at this")
        #expect(list.data[0].contentParts?[1].type == "image_url")
        #expect(list.data[0].contentParts?[1].imageURL?.url == "https://example.com/image.png")
        #expect(list.data[0].contentParts?[1].imageURL?.detail == "high")
        #expect(list.data[1].role == .tool)
        #expect(list.data[1].content == "Tool result")
        #expect(list.data[1].toolCallID == "call_123")
        #expect(list.data[1].contentParts == nil)
    }

    @Test
    func chatCompletionTypesAreSendable() {
        assertSendable(OpenAIChatCompletionCreateRequest(model: .gpt4oMini, messages: [.user("Hello")]))
        assertSendable(OpenAIChatCompletionUpdateRequest(metadata: ["env": "test"]))
        assertSendable(OpenAIChatCompletionListRequest(
            after: "chatcmpl_123",
            limit: 10,
            model: "gpt-4o-mini",
            metadata: ["env": "test"],
            order: .desc
        ))
        assertSendable(OpenAIChatCompletionMessageListRequest(after: "msg_123", limit: 10, order: .asc))
        assertSendable(OpenAIChatCompletionListOrder.asc)
        assertSendable(OpenAIChatCompletionMessageListOrder.desc)
        assertSendable(OpenAIChatCompletionError.missingCompletionID)
        assertSendable(OpenAIChatCompletionModel.gpt41Mini)
        assertSendable(OpenAIChatCompletionMessage.user("Hello"))
        assertSendable(OpenAIChatCompletionMessageRole.assistant)
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletion.self, from: chatCompletionResponse().body))
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletionList.self, from: chatCompletionListResponse().body))
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletionDeleted.self, from: chatCompletionDeletedResponse().body))
        assertSendable(try! JSONDecoder().decode(
            OpenAIChatCompletionMessageList.self,
            from: chatCompletionMessageListResponse().body
        ))
        assertSendable(try! JSONDecoder().decode(
            OpenAIChatCompletionStoredMessage.self,
            from: Data(#"{"id":"msg_123","role":"assistant","content":"Hi","content_parts":null}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(
            OpenAIChatCompletionStoredMessageContentPart.self,
            from: Data(#"{"type":"text","text":"Hi"}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(
            OpenAIChatCompletionStoredMessageContentPartImageURL.self,
            from: Data(#"{"url":"https://example.com/image.png","detail":"low"}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletionUsage.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletionChunk.self, from: Data(streamChunk(content: "Hi").utf8)))
        assertSendable(try! JSONDecoder().decode(
            OpenAIChatCompletionChunkChoice.self,
            from: Data(#"{"index":0,"delta":{"content":"Hi"}}"#.utf8)
        ))
        assertSendable(try! JSONDecoder().decode(OpenAIChatCompletionChunkDelta.self, from: Data(#"{"content":"Hi"}"#.utf8)))
        assertSendable(OpenAIChatCompletionStreamError(
            error: OpenAIError(message: "bad stream", type: nil, param: nil, code: nil),
            rawJSON: nil
        ))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func collect(
        _ stream: AsyncThrowingStream<OpenAIChatCompletionChunk, Error>
    ) async throws -> [OpenAIChatCompletionChunk] {
        var chunks: [OpenAIChatCompletionChunk] = []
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

    private func expectMissingCompletionID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing completion ID error")
        } catch let error as OpenAIChatCompletionError {
            #expect(error == .missingCompletionID)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func chatCompletionResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "chatcmpl_123",
              "object": "chat.completion",
              "created": 1713837200,
              "model": "gpt-4o-mini",
              "choices": [
                {
                  "index": 0,
                  "message": { "role": "assistant", "content": "Hello there.", "refusal": null },
                  "finish_reason": "stop"
                },
                {
                  "index": 1,
                  "message": { "role": "assistant", "content": null, "refusal": "No." },
                  "finish_reason": "content_filter"
                }
              ],
              "usage": { "prompt_tokens": 3, "completion_tokens": 4, "total_tokens": 7 },
              "system_fingerprint": "fp_123",
              "service_tier": "default"
            }
            """.utf8)
        )
    }

    private func chatCompletionListResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "data": [
                {
                  "id": "chatcmpl_123",
                  "object": "chat.completion",
                  "created": 1713837200,
                  "model": "gpt-4o-mini",
                  "choices": [
                    {
                      "index": 0,
                      "message": { "role": "assistant", "content": "Hello there.", "refusal": null },
                      "finish_reason": "stop"
                    }
                  ],
                  "usage": { "prompt_tokens": 3, "completion_tokens": 4, "total_tokens": 7 }
                }
              ],
              "first_id": "chatcmpl_123",
              "last_id": "chatcmpl_123",
              "has_more": false
            }
            """.utf8)
        )
    }

    private func chatCompletionListResponseWithoutObject() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "data": [
                {
                  "id": "chatcmpl_123",
                  "created": 1713837200,
                  "model": "gpt-4o-mini",
                  "choices": [
                    {
                      "index": 0,
                      "message": { "role": "assistant", "content": "Hello there.", "refusal": null },
                      "finish_reason": "stop"
                    }
                  ],
                  "usage": { "prompt_tokens": 3, "completion_tokens": 4, "total_tokens": 7 }
                }
              ],
              "first_id": "chatcmpl_123",
              "last_id": "chatcmpl_123"
            }
            """.utf8)
        )
    }

    private func chatCompletionDeletedResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "chatcmpl_123",
              "object": "chat.completion.deleted",
              "deleted": true
            }
            """.utf8)
        )
    }

    private func chatCompletionMessageListResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "data": [
                {
                  "id": "msg_001",
                  "role": "user",
                  "content": "Look at this",
                  "name": "tester",
                  "tool_call_id": null,
                  "refusal": null,
                  "content_parts": [
                    { "type": "text", "text": "Look at this" },
                    {
                      "type": "image_url",
                      "image_url": {
                        "url": "https://example.com/image.png",
                        "detail": "high"
                      }
                    }
                  ]
                },
                {
                  "id": "msg_002",
                  "role": "tool",
                  "content": "Tool result",
                  "tool_call_id": "call_123",
                  "content_parts": null
                }
              ],
              "first_id": "msg_001",
              "last_id": "msg_002",
              "has_more": true
            }
            """.utf8)
        )
    }

    private func chatCompletionMessageListResponseWithoutObject() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "data": [
                {
                  "id": "msg_001",
                  "role": "user",
                  "content": "Look at this",
                  "content_parts": null
                }
              ],
              "first_id": "msg_001",
              "last_id": "msg_001"
            }
            """.utf8)
        )
    }

    private func streamChunk(role: String? = nil, content: String, refusal: String? = nil) -> String {
        var fields: [String] = []
        if let role {
            fields.append(#""role":"\#(role)""#)
        }
        fields.append(#""content":"\#(content)""#)
        if let refusal {
            fields.append(#""refusal":"\#(refusal)""#)
        }

        return """
        {
          "id": "chatcmpl_123",
          "object": "chat.completion.chunk",
          "created": 1713837200,
          "model": "gpt-4o-mini",
          "choices": [
            {
              "index": 0,
              "delta": { \(fields.joined(separator: ",")) },
              "finish_reason": null
            }
          ],
          "usage": null,
          "system_fingerprint": "fp_123",
          "service_tier": "default"
        }
        """
    }
}
