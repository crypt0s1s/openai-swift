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
        transport.enqueueError(OpenAITransportError.invalidResponse)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
            Issue.record("Expected transport error")
        } catch let error as OpenAITransportError {
            #expect(error == .invalidResponse)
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
        assertSendable(try! JSONDecoder().decode(OpenAIResponse.self, from: Data(#"{"id":"resp_123"}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseUsage.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseOutputItem.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseContent.self, from: Data(#"{}"#.utf8)))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func successResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"{"id":"resp_123","status":"completed"}"#.utf8)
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
