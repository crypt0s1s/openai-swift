@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIBatchesTests {
    @Test
    func batchesCreateSendsJSONBodyAndDecodesFullResponse() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(batchResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let batch = try await client.batches.create(OpenAIBatchCreateRequest(
            inputFileID: "file_input",
            endpoint: .responses,
            metadata: ["foo": "bar"],
            outputExpiresAfter: OpenAIBatchOutputExpiresAfter(seconds: 3_600)
        ))

        #expect(batch.id == "batch_123")
        #expect(batch.object == "batch")
        #expect(batch.cancelledAt == 1)
        #expect(batch.cancellingAt == 2)
        #expect(batch.completedAt == 3)
        #expect(batch.completionWindow == .hours24)
        #expect(batch.createdAt == 4)
        #expect(batch.endpoint == .responses)
        #expect(batch.errorFileID == "file_error")
        #expect(batch.errors == OpenAIBatchErrors(
            data: [
                OpenAIBatchErrorObject(code: "invalid_json", line: 7, message: "Bad JSON", param: "body"),
            ],
            object: "list"
        ))
        #expect(batch.expiredAt == 5)
        #expect(batch.expiresAt == 6)
        #expect(batch.failedAt == 7)
        #expect(batch.finalizingAt == 8)
        #expect(batch.inProgressAt == 9)
        #expect(batch.inputFileID == "file_input")
        #expect(batch.metadata == ["foo": "bar"])
        #expect(batch.model == "gpt-4.1-mini")
        #expect(batch.outputFileID == "file_output")
        #expect(batch.requestCounts == OpenAIBatchRequestCounts(completed: 10, failed: 1, total: 11))
        #expect(batch.status == .completed)
        #expect(batch.usage == OpenAIBatchUsage(
            inputTokens: 100,
            inputTokensDetails: OpenAIBatchUsageInputTokensDetails(cachedTokens: 20),
            outputTokens: 30,
            outputTokensDetails: OpenAIBatchUsageOutputTokensDetails(reasoningTokens: 5),
            totalTokens: 130
        ))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/batches")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")

        let body = try JSONSerialization.jsonObject(with: try #require(request.body)) as? [String: Any]
        #expect(body?["input_file_id"] as? String == "file_input")
        #expect(body?["endpoint"] as? String == "/v1/responses")
        #expect(body?["completion_window"] as? String == "24h")
        #expect(body?["metadata"] as? [String: String] == ["foo": "bar"])
        let outputExpiresAfter = body?["output_expires_after"] as? [String: Any]
        #expect(outputExpiresAfter?["seconds"] as? Int == 3_600)
        #expect(outputExpiresAfter?["anchor"] as? String == "created_at")
    }

    @Test
    func batchesNewAliasesCreate() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(minimalBatchResponse(id: "batch_new"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let batch = try await client.batches.new(OpenAIBatchCreateRequest(
            inputFileID: "file_input",
            endpoint: .chatCompletions
        ))

        #expect(batch.id == "batch_new")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/batches")
    }

    @Test
    func batchesGetEscapesBatchIDAndEmptyGetFailsBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = [
            "batch/with/slash",
            "batch with space",
            "batch?query",
            "batch#fragment",
            "batch%percent",
        ]

        for id in ids {
            transport.enqueueResponse(minimalBatchResponse(id: id))
            _ = try await client.batches.get(id)
        }

        await expectMissingBatchID {
            _ = try await client.batches.get("")
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/batches/batch%2Fwith%2Fslash",
            "https://api.openai.com/v1/batches/batch%20with%20space",
            "https://api.openai.com/v1/batches/batch%3Fquery",
            "https://api.openai.com/v1/batches/batch%23fragment",
            "https://api.openai.com/v1/batches/batch%25percent",
        ])
    }

    @Test
    func batchesListEncodesQueryAfterThenZeroLimit() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(batchListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.batches.list(OpenAIBatchListRequest(after: "batch/previous?", limit: 0))

        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/batches?after=batch%2Fprevious%3F&limit=0")
        #expect(request.body == nil)
    }

    @Test
    func batchesListAutoPagingPreservesLimitAndOnlyOverridesAfter() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(batchListResponse(id: "batch_1", lastID: "batch_1", hasMore: true))
        transport.enqueueResponse(batchListResponse(id: "batch_2", lastID: "batch_2", hasMore: false))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        var ids: [String] = []
        for try await batch in client.batches.listAutoPaging(OpenAIBatchListRequest(after: "batch_start", limit: 2)) {
            ids.append(batch.id)
        }

        #expect(ids == ["batch_1", "batch_2"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/batches?after=batch_start&limit=2",
            "https://api.openai.com/v1/batches?after=batch_1&limit=2",
        ])
    }

    @Test
    func batchesCancelPostsEscapedIDAndEmptyCancelFailsBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(minimalBatchResponse(id: "batch/with/slash"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let batch = try await client.batches.cancel("batch/with/slash")
        await expectMissingBatchID {
            _ = try await client.batches.cancel("")
        }

        #expect(batch.id == "batch/with/slash")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/batches/batch%2Fwith%2Fslash/cancel")
        #expect(request.body == nil)
        #expect(transport.requests.count == 1)
    }

    @Test
    func batchesMinimalResponseDecodesWithOptionalFieldsNil() throws {
        let batch = try JSONDecoder().decode(OpenAIBatch.self, from: Data(#"{"id":"batch_min"}"#.utf8))

        #expect(batch.id == "batch_min")
        #expect(batch.object == nil)
        #expect(batch.completionWindow == nil)
        #expect(batch.createdAt == nil)
        #expect(batch.endpoint == nil)
        #expect(batch.inputFileID == nil)
        #expect(batch.status == nil)
        #expect(batch.requestCounts == nil)
        #expect(batch.usage == nil)
    }

    @Test
    func batchRawStringTypesEncodeAndDecodeAsJSONStringValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        #expect(String(decoding: try encoder.encode(OpenAIBatchStatus.inProgress), as: UTF8.self) == #""in_progress""#)
        let encodedEndpoint = try encoder.encode(OpenAIBatchEndpoint.imageEdits)
        #expect(try decoder.decode(String.self, from: encodedEndpoint) == "/v1/images/edits")
        #expect(!String(decoding: encodedEndpoint, as: UTF8.self).contains("rawValue"))
        #expect(String(decoding: try encoder.encode(OpenAIBatchCompletionWindow.hours24), as: UTF8.self) == #""24h""#)

        #expect(try decoder.decode(OpenAIBatchStatus.self, from: Data(#""cancelled""#.utf8)) == .cancelled)
        #expect(try decoder.decode(OpenAIBatchEndpoint.self, from: Data(#""/v1/videos""#.utf8)) == .videos)
        #expect(try decoder.decode(OpenAIBatchCompletionWindow.self, from: Data(#""24h""#.utf8)) == .hours24)
    }

    @Test
    func batchTypesAreSendable() throws {
        assertSendable(OpenAIBatchError.missingBatchID)
        assertSendable(OpenAIBatchStatus.validating)
        assertSendable(OpenAIBatchEndpoint.responses)
        assertSendable(OpenAIBatchCompletionWindow.hours24)
        assertSendable(OpenAIBatchCreateRequest(
            inputFileID: "file_input",
            endpoint: .embeddings,
            outputExpiresAfter: OpenAIBatchOutputExpiresAfter(seconds: 3_600)
        ))
        assertSendable(OpenAIBatchListRequest(after: "batch_1", limit: 0))
        assertSendable(try JSONDecoder().decode(OpenAIBatch.self, from: Data(#"{"id":"batch_1"}"#.utf8)))
        assertSendable(try JSONDecoder().decode(OpenAIBatchErrors.self, from: Data(#"{"data":[],"object":"list"}"#.utf8)))
        assertSendable(try JSONDecoder().decode(OpenAIBatchUsage.self, from: Data(#"{}"#.utf8)))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func expectMissingBatchID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing batch ID")
        } catch OpenAIBatchError.missingBatchID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func minimalBatchResponse(id: String) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"\#(id)"}"#.utf8))
    }

    private func batchListResponse(id: String = "batch_1", lastID: String = "batch_1", hasMore: Bool = false) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "data": [
                {"id": "\(id)"}
              ],
              "first_id": "\(id)",
              "last_id": "\(lastID)",
              "has_more": \(hasMore)
            }
            """.utf8)
        )
    }

    private func batchResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id": "batch_123",
              "object": "batch",
              "cancelled_at": 1,
              "cancelling_at": 2,
              "completed_at": 3,
              "completion_window": "24h",
              "created_at": 4,
              "endpoint": "/v1/responses",
              "error_file_id": "file_error",
              "errors": {
                "data": [
                  {
                    "code": "invalid_json",
                    "line": 7,
                    "message": "Bad JSON",
                    "param": "body"
                  }
                ],
                "object": "list"
              },
              "expired_at": 5,
              "expires_at": 6,
              "failed_at": 7,
              "finalizing_at": 8,
              "in_progress_at": 9,
              "input_file_id": "file_input",
              "metadata": {
                "foo": "bar"
              },
              "model": "gpt-4.1-mini",
              "output_file_id": "file_output",
              "request_counts": {
                "completed": 10,
                "failed": 1,
                "total": 11
              },
              "status": "completed",
              "usage": {
                "input_tokens": 100,
                "input_tokens_details": {
                  "cached_tokens": 20
                },
                "output_tokens": 30,
                "output_tokens_details": {
                  "reasoning_tokens": 5
                },
                "total_tokens": 130
              }
            }
            """.utf8)
        )
    }
}
