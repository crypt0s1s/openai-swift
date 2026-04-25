@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIModelsTests {
    @Test
    func modelsListSendsGETToModelsWithNilBodyDefaultAcceptAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "data": [
                {
                  "id": "gpt-4.1-mini",
                  "created": 1713837200,
                  "object": "model",
                  "owned_by": "openai"
                }
              ]
            }
            """.utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let models = try await client.models.list()

        #expect(models == OpenAIModelList(
            object: "list",
            data: [
                OpenAIModel(
                    id: "gpt-4.1-mini",
                    created: 1_713_837_200,
                    object: "model",
                    ownedBy: "openai"
                ),
            ]
        ))
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/models")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func modelsGetSendsGETToModelWithNilBodyAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(modelResponse(id: "gpt-4.1-mini"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let model = try await client.models.get("gpt-4.1-mini")

        #expect(model.id == "gpt-4.1-mini")
        #expect(model.created == 1_713_837_200)
        #expect(model.object == "model")
        #expect(model.ownedBy == "openai")
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/models/gpt-4.1-mini")
        #expect(request.body == nil)
    }

    @Test
    func modelsDeleteSendsDELETEToModelWithNilBodyDefaultAcceptAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"{"id":"ft:gpt-4.1-mini:org:custom","deleted":true,"object":"model"}"#.utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let deleted = try await client.models.delete("ft:gpt-4.1-mini:org:custom")

        #expect(deleted == OpenAIModelDeleted(
            id: "ft:gpt-4.1-mini:org:custom",
            deleted: true,
            object: "model"
        ))
        let request = try #require(transport.requests.first)
        #expect(request.method == "DELETE")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/models/ft:gpt-4.1-mini:org:custom")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func modelsGetEscapesModelIDAsSinglePathSegmentAndPreservesColon() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = [
            "model/with/slash",
            "model with space",
            "model?query",
            "model#fragment",
            "model%percent",
            "ft:gpt-4.1-mini:org:custom",
        ]

        for id in ids {
            transport.enqueueResponse(modelResponse(id: id))
            _ = try await client.models.get(id)
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/models/model%2Fwith%2Fslash",
            "https://api.openai.com/v1/models/model%20with%20space",
            "https://api.openai.com/v1/models/model%3Fquery",
            "https://api.openai.com/v1/models/model%23fragment",
            "https://api.openai.com/v1/models/model%25percent",
            "https://api.openai.com/v1/models/ft:gpt-4.1-mini:org:custom",
        ])
    }

    @Test
    func modelsEmptyModelIDFailsBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingModelID {
            _ = try await client.models.get("")
        }
        await expectMissingModelID {
            _ = try await client.models.delete("")
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func modelTypesAreSendable() throws {
        assertSendable(OpenAIModelError.missingModelID)
        assertSendable(try JSONDecoder().decode(OpenAIModelList.self, from: Data(#"{"object":"list","data":[]}"#.utf8)))
        assertSendable(try JSONDecoder().decode(OpenAIModel.self, from: Data(#"{"id":"gpt-4.1-mini"}"#.utf8)))
        assertSendable(try JSONDecoder().decode(
            OpenAIModelDeleted.self,
            from: Data(#"{"id":"ft:gpt-4.1-mini:org:custom","deleted":true}"#.utf8)
        ))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func expectMissingModelID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing model ID")
        } catch OpenAIModelError.missingModelID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func modelResponse(id: String) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "\(id)",
              "created": 1713837200,
              "object": "model",
              "owned_by": "openai"
            }
            """.utf8)
        )
    }
}
