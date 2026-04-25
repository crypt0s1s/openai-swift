@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIModerationsTests {
    @Test
    func moderationsCreateSendsPOSTToModerationsWithManagedHeadersAndBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.moderations.create(.init(input: "Check this"))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/moderations")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")

        let body = try requestBodyObject(from: transport)
        #expect(body["input"] as? String == "Check this")
    }

    @Test
    func moderationsCreateEncodesMinimalStringInputAndOmitsNilModel() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.moderations.create(.init(input: "Check this"))

        let body = try requestBodyObject(from: transport)
        #expect(body["input"] as? String == "Check this")
        #expect(body["model"] == nil)
        #expect(body.keys.sorted() == ["input"])
    }

    @Test
    func moderationsCreateEncodesOptionalModel() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.moderations.create(.init(input: "Check this", model: .omniModerationLatest))

        let body = try requestBodyObject(from: transport)
        #expect(body["input"] as? String == "Check this")
        #expect(body["model"] as? String == "omni-moderation-latest")
        #expect(body.keys.sorted() == ["input", "model"])
    }

    @Test
    func moderationsCreateEncodesStringArrayInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.moderations.create(.init(input: ["one", "two"]))

        let body = try requestBodyObject(from: transport)
        #expect(body["input"] as? [String] == ["one", "two"])
    }

    @Test
    func moderationsCreateEncodesMultimodalInputWithInternalDiscriminators() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.moderations.create(.init(input: [
            .text("caption"),
            .imageURL("https://example.com/image.png"),
        ]))

        let body = try requestBodyObject(from: transport)
        let input = try #require(body["input"] as? [[String: Any]])
        #expect(input.count == 2)
        #expect(input[0]["type"] as? String == "text")
        #expect(input[0]["text"] as? String == "caption")
        #expect(input[1]["type"] as? String == "image_url")
        let imageURL = try #require(input[1]["image_url"] as? [String: Any])
        #expect(imageURL["url"] as? String == "https://example.com/image.png")
    }

    @Test
    func moderationsCreateDecodesAllCategoryKeys() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(moderationResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.moderations.create(.init(input: "Check this"))
        let result = try #require(response.results.first)

        #expect(response.id == "modr_123")
        #expect(response.model == "omni-moderation-latest")
        #expect(result.flagged == true)
        #expect(result.categories.harassment == true)
        #expect(result.categories.harassmentThreatening == false)
        #expect(result.categories.hate == false)
        #expect(result.categories.hateThreatening == true)
        #expect(result.categories.illicit == false)
        #expect(result.categories.illicitViolent == true)
        #expect(result.categories.selfHarm == false)
        #expect(result.categories.selfHarmInstructions == true)
        #expect(result.categories.selfHarmIntent == false)
        #expect(result.categories.sexual == true)
        #expect(result.categories.sexualMinors == false)
        #expect(result.categories.violence == true)
        #expect(result.categories.violenceGraphic == false)

        #expect(result.categoryScores.harassment == 0.01)
        #expect(result.categoryScores.harassmentThreatening == 0.02)
        #expect(result.categoryScores.hate == 0.03)
        #expect(result.categoryScores.hateThreatening == 0.04)
        #expect(result.categoryScores.illicit == 0.05)
        #expect(result.categoryScores.illicitViolent == 0.06)
        #expect(result.categoryScores.selfHarm == 0.07)
        #expect(result.categoryScores.selfHarmInstructions == 0.08)
        #expect(result.categoryScores.selfHarmIntent == 0.09)
        #expect(result.categoryScores.sexual == 0.10)
        #expect(result.categoryScores.sexualMinors == 0.11)
        #expect(result.categoryScores.violence == 0.12)
        #expect(result.categoryScores.violenceGraphic == 0.13)

        #expect(result.categoryAppliedInputTypes.harassment == ["text"])
        #expect(result.categoryAppliedInputTypes.harassmentThreatening == ["text", "image"])
        #expect(result.categoryAppliedInputTypes.hate == ["image"])
        #expect(result.categoryAppliedInputTypes.hateThreatening == [])
        #expect(result.categoryAppliedInputTypes.illicit == ["text"])
        #expect(result.categoryAppliedInputTypes.illicitViolent == ["image"])
        #expect(result.categoryAppliedInputTypes.selfHarm == ["text"])
        #expect(result.categoryAppliedInputTypes.selfHarmInstructions == ["text", "image"])
        #expect(result.categoryAppliedInputTypes.selfHarmIntent == [])
        #expect(result.categoryAppliedInputTypes.sexual == ["image"])
        #expect(result.categoryAppliedInputTypes.sexualMinors == ["text"])
        #expect(result.categoryAppliedInputTypes.violence == ["text", "image"])
        #expect(result.categoryAppliedInputTypes.violenceGraphic == ["image"])
    }

    @Test
    func moderationTypesAreSendable() throws {
        assertSendable(OpenAIModerationCreateRequest(input: "Check this"))
        assertSendable(OpenAIModerationInput.multimodal([.text("caption")]))
        assertSendable(OpenAIModerationInputItem.imageURL("https://example.com/image.png"))
        assertSendable(OpenAIModerationImageURL(url: "https://example.com/image.png"))
        assertSendable(OpenAIModerationModel.omniModerationLatest)

        let response = try JSONDecoder().decode(OpenAIModerationCreateResponse.self, from: moderationResponse().body)
        let result = try #require(response.results.first)
        assertSendable(response)
        assertSendable(result)
        assertSendable(result.categories)
        assertSendable(result.categoryScores)
        assertSendable(result.categoryAppliedInputTypes)
    }

    private func requestBodyObject(from transport: FakeOpenAITransport) throws -> [String: Any] {
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func moderationResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "modr_123",
              "model": "omni-moderation-latest",
              "results": [
                {
                  "flagged": true,
                  "categories": {
                    "harassment": true,
                    "harassment/threatening": false,
                    "hate": false,
                    "hate/threatening": true,
                    "illicit": false,
                    "illicit/violent": true,
                    "self-harm": false,
                    "self-harm/instructions": true,
                    "self-harm/intent": false,
                    "sexual": true,
                    "sexual/minors": false,
                    "violence": true,
                    "violence/graphic": false
                  },
                  "category_scores": {
                    "harassment": 0.01,
                    "harassment/threatening": 0.02,
                    "hate": 0.03,
                    "hate/threatening": 0.04,
                    "illicit": 0.05,
                    "illicit/violent": 0.06,
                    "self-harm": 0.07,
                    "self-harm/instructions": 0.08,
                    "self-harm/intent": 0.09,
                    "sexual": 0.10,
                    "sexual/minors": 0.11,
                    "violence": 0.12,
                    "violence/graphic": 0.13
                  },
                  "category_applied_input_types": {
                    "harassment": ["text"],
                    "harassment/threatening": ["text", "image"],
                    "hate": ["image"],
                    "hate/threatening": [],
                    "illicit": ["text"],
                    "illicit/violent": ["image"],
                    "self-harm": ["text"],
                    "self-harm/instructions": ["text", "image"],
                    "self-harm/intent": [],
                    "sexual": ["image"],
                    "sexual/minors": ["text"],
                    "violence": ["text", "image"],
                    "violence/graphic": ["image"]
                  }
                }
              ]
            }
            """.utf8)
        )
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }
}
