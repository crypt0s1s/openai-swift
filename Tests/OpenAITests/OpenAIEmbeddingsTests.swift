@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIEmbeddingsTests {
    @Test
    func embeddingsCreateSendsPOSTToEmbeddingsWithManagedHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(floatEmbeddingResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.embeddings.create(.init(model: .textEmbedding3Small, input: "Hello"))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/embeddings")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func embeddingsCreateEncodesMinimalStringInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(floatEmbeddingResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.embeddings.create(.init(model: .textEmbedding3Small, input: "Hello"))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "text-embedding-3-small")
        #expect(body["input"] as? String == "Hello")
        #expect(body.keys.sorted() == ["input", "model"])
    }

    @Test
    func embeddingsCreateEncodesOptionalParameters() async throws {
        let largeDimensions: Int64 = 4_294_967_296
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(floatEmbeddingResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.embeddings.create(.init(
            model: .textEmbedding3Large,
            input: "Hello",
            dimensions: largeDimensions,
            encodingFormat: .float,
            user: "user_123"
        ))

        let body = try requestBodyObject(from: transport)
        #expect(body["model"] as? String == "text-embedding-3-large")
        #expect(body["input"] as? String == "Hello")
        #expect(body["dimensions"] as? Int64 == largeDimensions)
        #expect(body["encoding_format"] as? String == "float")
        #expect(body["user"] as? String == "user_123")
        #expect(body.keys.sorted() == ["dimensions", "encoding_format", "input", "model", "user"])
    }

    @Test
    func embeddingsCreateEncodesInputUnionValues() throws {
        let largeToken: Int64 = 4_294_967_296
        #expect(try encodedInput(.init(model: .textEmbedding3Small, input: ["one", "two"])) as? [String] == [
            "one",
            "two",
        ])
        #expect(try encodedInput(.init(model: .textEmbedding3Small, tokens: [1, 2, largeToken])) as? [Int64] == [1, 2, largeToken])
        #expect(try encodedInput(.init(model: .textEmbedding3Small, tokenArrays: [[1, largeToken], [3, 4]])) as? [[Int64]] == [
            [1, largeToken],
            [3, 4],
        ])
    }

    @Test
    func embeddingsCreateDecodesFloatEmbeddingResponse() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(floatEmbeddingResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.embeddings.create(.init(model: .textEmbedding3Small, input: "Hello"))

        #expect(response == OpenAIEmbeddingCreateResponse(
            data: [
                OpenAIEmbedding(
                    embedding: .floats([0.0123, -0.0456]),
                    index: 4_294_967_296,
                    object: "embedding"
                ),
            ],
            model: "text-embedding-3-small",
            object: "list",
            usage: OpenAIEmbeddingUsage(promptTokens: 7, totalTokens: 7)
        ))
    }

    @Test
    func embeddingsCreateWithBase64FormatDecodesStringEmbedding() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "model": "text-embedding-3-small",
              "data": [
                {
                  "object": "embedding",
                  "index": 0,
                  "embedding": "SGVsbG8="
                }
              ],
              "usage": {
                "prompt_tokens": 2,
                "total_tokens": 2
              }
            }
            """.utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.embeddings.create(.init(
            model: .textEmbedding3Small,
            input: "Hello",
            encodingFormat: .base64
        ))

        #expect(response.data.first?.embedding == .base64("SGVsbG8="))
        let body = try requestBodyObject(from: transport)
        #expect(body["encoding_format"] as? String == "base64")
    }

    @Test
    func embeddingTypesAreSendable() throws {
        assertSendable(OpenAIEmbeddingCreateRequest(model: .textEmbeddingAda002, input: "Hello"))
        assertSendable(OpenAIEmbeddingInput.tokens([1, 2, 3]))
        assertSendable(OpenAIEmbeddingModel.textEmbedding3Large)
        assertSendable(OpenAIEmbeddingEncodingFormat.base64)
        assertSendable(try JSONDecoder().decode(
            OpenAIEmbeddingCreateResponse.self,
            from: floatEmbeddingResponse().body
        ))
        assertSendable(OpenAIEmbeddingValue.base64("SGVsbG8="))
    }

    private func encodedInput(_ request: OpenAIEmbeddingCreateRequest) throws -> Any? {
        let data = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return object["input"]
    }

    private func requestBodyObject(from transport: FakeOpenAITransport) throws -> [String: Any] {
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func floatEmbeddingResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "model": "text-embedding-3-small",
              "data": [
                {
                  "object": "embedding",
                  "index": 4294967296,
                  "embedding": [0.0123, -0.0456]
                }
              ],
              "usage": {
                "prompt_tokens": 7,
                "total_tokens": 7
              }
            }
            """.utf8)
        )
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }
}
