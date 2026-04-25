@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIUploadsTests {
    @Test
    func uploadsCreateSendsJSONAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadResponse(id: "upload_create", status: "pending", fileJSON: "null"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let upload = try await client.uploads.create(OpenAIUploadCreateRequest(
            bytes: 100,
            filename: "input.jsonl",
            mimeType: "application/jsonl",
            purpose: .batch,
            expiresAfter: OpenAIUploadExpiresAfter(seconds: 3_600)
        ))

        #expect(upload.id == "upload_create")
        #expect(upload.bytes == 100)
        #expect(upload.filename == "input.jsonl")
        #expect(upload.purpose == .batch)
        #expect(upload.status == .pending)
        #expect(upload.file == nil)

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["OpenAI-Beta"] == nil)
        let body = try requestJSON(request)
        #expect(body["bytes"] as? Int == 100)
        #expect(body["filename"] as? String == "input.jsonl")
        #expect(body["mime_type"] as? String == "application/jsonl")
        #expect(body["purpose"] as? String == "batch")
        let expiresAfter = try #require(body["expires_after"] as? [String: Any])
        #expect(expiresAfter["seconds"] as? Int == 3_600)
        #expect(expiresAfter["anchor"] as? String == "created_at")
    }

    @Test
    func uploadsNewAliasesCreate() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadResponse(id: "upload_new", status: "pending", fileJSON: "null"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let upload = try await client.uploads.new(OpenAIUploadCreateRequest(
            bytes: 5,
            filename: "input.txt",
            mimeType: "text/plain",
            purpose: .assistants
        ))

        #expect(upload.id == "upload_new")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads")
    }

    @Test
    func uploadsCompleteSendsOrderedPartIDsAndMD5() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadResponse(id: "upload_complete", status: "completed", fileJSON: fileObjectJSON(id: "file_1")))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let upload = try await client.uploads.complete("upload_complete", OpenAIUploadCompleteRequest(
            partIDs: ["part_2", "part_1"],
            md5: "YWJjZA=="
        ))

        #expect(upload.status == .completed)
        #expect(upload.file?.id == "file_1")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads/upload_complete/complete")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["OpenAI-Beta"] == nil)
        let body = try requestJSON(request)
        #expect(body["part_ids"] as? [String] == ["part_2", "part_1"])
        #expect(body["md5"] as? String == "YWJjZA==")
    }

    @Test
    func uploadsCancelSendsPostWithNilBodyAndNoContentType() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadResponse(id: "upload_cancel", status: "cancelled", fileJSON: "null"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let upload = try await client.uploads.cancel("upload_cancel")

        #expect(upload.status == .cancelled)
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads/upload_cancel/cancel")
        #expect(request.body == nil)
        #expect(request.headers["Content-Type"] == nil)
        #expect(request.headers["OpenAI-Beta"] == nil)
    }

    @Test
    func uploadPartsCreateSendsMultipartWithDefaultFilenameAndContentType() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadPartResponse(id: "part_default"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let part = try await client.uploads.parts.create("upload_1", OpenAIUploadPartCreateRequest(data: Data("hello".utf8)))

        #expect(part.id == "part_default")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads/upload_1/parts")
        #expect(request.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=openai-swift-") == true)
        #expect(request.headers["OpenAI-Beta"] == nil)
        let body = String(decoding: try #require(request.body), as: UTF8.self)
        #expect(body.contains("Content-Disposition: form-data; name=\"data\"; filename=\"anonymous_file\"\r\nContent-Type: application/octet-stream\r\n\r\n"))
        #expect(body.contains("hello"))
    }

    @Test
    func uploadPartsCreateHonorsCustomFilenameAndContentType() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadPartResponse(id: "part_custom"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.uploads.parts.create("upload_1", OpenAIUploadPartCreateRequest(
            data: Data(#"{"custom_id":"1"}"#.utf8),
            filename: "batch.jsonl",
            contentType: "application/jsonl"
        ))

        let request = try #require(transport.requests.first)
        let body = String(decoding: try #require(request.body), as: UTF8.self)
        #expect(body.contains("Content-Disposition: form-data; name=\"data\"; filename=\"batch.jsonl\"\r\nContent-Type: application/jsonl\r\n\r\n"))
        #expect(body.contains(#"{"custom_id":"1"}"#))
    }

    @Test
    func uploadPartsNewAliasesCreate() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(uploadPartResponse(id: "part_new"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let part = try await client.uploads.parts.new("upload_1", OpenAIUploadPartCreateRequest(data: Data("hello".utf8)))

        #expect(part.id == "part_new")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/uploads/upload_1/parts")
    }

    @Test
    func uploadsPercentEncodeUploadIDsAsSinglePathSegment() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = [
            "upload/with/slash",
            "upload with space",
            "upload?query",
            "upload#fragment",
            "upload%percent",
        ]

        for id in ids {
            transport.enqueueResponse(uploadResponse(id: id, status: "completed", fileJSON: "null"))
            _ = try await client.uploads.complete(id, OpenAIUploadCompleteRequest(partIDs: []))
        }
        for id in ids {
            transport.enqueueResponse(uploadResponse(id: id, status: "cancelled", fileJSON: "null"))
            _ = try await client.uploads.cancel(id)
        }
        for id in ids {
            transport.enqueueResponse(uploadPartResponse(id: "part_\(id)"))
            _ = try await client.uploads.parts.create(id, OpenAIUploadPartCreateRequest(data: Data()))
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/uploads/upload%2Fwith%2Fslash/complete",
            "https://api.openai.com/v1/uploads/upload%20with%20space/complete",
            "https://api.openai.com/v1/uploads/upload%3Fquery/complete",
            "https://api.openai.com/v1/uploads/upload%23fragment/complete",
            "https://api.openai.com/v1/uploads/upload%25percent/complete",
            "https://api.openai.com/v1/uploads/upload%2Fwith%2Fslash/cancel",
            "https://api.openai.com/v1/uploads/upload%20with%20space/cancel",
            "https://api.openai.com/v1/uploads/upload%3Fquery/cancel",
            "https://api.openai.com/v1/uploads/upload%23fragment/cancel",
            "https://api.openai.com/v1/uploads/upload%25percent/cancel",
            "https://api.openai.com/v1/uploads/upload%2Fwith%2Fslash/parts",
            "https://api.openai.com/v1/uploads/upload%20with%20space/parts",
            "https://api.openai.com/v1/uploads/upload%3Fquery/parts",
            "https://api.openai.com/v1/uploads/upload%23fragment/parts",
            "https://api.openai.com/v1/uploads/upload%25percent/parts",
        ])
    }

    @Test
    func uploadsEmptyUploadIDFailsBeforeTransport() async {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingUploadID {
            _ = try await client.uploads.complete("", OpenAIUploadCompleteRequest(partIDs: []))
        }
        await expectMissingUploadID {
            _ = try await client.uploads.cancel("")
        }
        await expectMissingUploadID {
            _ = try await client.uploads.parts.create("", OpenAIUploadPartCreateRequest(data: Data()))
        }
        await expectMissingUploadID {
            _ = try await client.uploads.parts.new("", OpenAIUploadPartCreateRequest(data: Data()))
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func decodePendingUploadWithFileNullOrMissing() throws {
        let decoder = JSONDecoder()

        let nullFile = try decoder.decode(OpenAIUpload.self, from: uploadResponseBody(
            id: "upload_null",
            status: "pending",
            fileJSON: "null"
        ))
        let missingFile = try decoder.decode(OpenAIUpload.self, from: Data("""
        {
          "id": "upload_missing",
          "bytes": 100,
          "created_at": 1713837200,
          "expires_at": 1713840800,
          "filename": "input.jsonl",
          "object": "upload",
          "purpose": "batch",
          "status": "pending"
        }
        """.utf8))

        #expect(nullFile.file == nil)
        #expect(missingFile.file == nil)
        #expect(missingFile.object == "upload")
    }

    @Test
    func decodeCompletedUploadWithNestedFileObject() throws {
        let upload = try JSONDecoder().decode(OpenAIUpload.self, from: uploadResponseBody(
            id: "upload_completed",
            status: "completed",
            fileJSON: fileObjectJSON(id: "file_completed")
        ))

        #expect(upload.id == "upload_completed")
        #expect(upload.status == .completed)
        #expect(upload.file?.id == "file_completed")
        #expect(upload.file?.purpose == .batch)
    }

    @Test
    func decodeUploadPartFixture() throws {
        let part = try JSONDecoder().decode(OpenAIUploadPart.self, from: uploadPartResponseBody(id: "part_fixture"))

        #expect(part.id == "part_fixture")
        #expect(part.createdAt == 1_713_837_201)
        #expect(part.object == "upload.part")
        #expect(part.uploadID == "upload_1")
    }

    @Test
    func uploadRawStringTypesEncodeAndDecodeAsJSONStringValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        #expect(String(decoding: try encoder.encode(OpenAIUploadStatus.completed), as: UTF8.self) == #""completed""#)
        #expect(String(decoding: try encoder.encode(OpenAIUploadExpiresAfterAnchor.createdAt), as: UTF8.self) == #""created_at""#)
        #expect(try decoder.decode(OpenAIUploadStatus.self, from: Data(#""expired""#.utf8)) == .expired)
        #expect(try decoder.decode(OpenAIUploadExpiresAfterAnchor.self, from: Data(#""created_at""#.utf8)) == .createdAt)
    }

    @Test
    func uploadTypesAreSendable() throws {
        assertSendable(OpenAIUploadError.missingUploadID)
        assertSendable(OpenAIUploadStatus.pending)
        assertSendable(OpenAIUploadExpiresAfterAnchor.createdAt)
        assertSendable(OpenAIUploadExpiresAfter(seconds: 3_600))
        assertSendable(OpenAIUploadCreateRequest(
            bytes: 100,
            filename: "input.jsonl",
            mimeType: "application/jsonl",
            purpose: .batch,
            expiresAfter: OpenAIUploadExpiresAfter(seconds: 3_600)
        ))
        assertSendable(OpenAIUploadCompleteRequest(partIDs: ["part_1"], md5: "YWJjZA=="))
        assertSendable(OpenAIUploadPartCreateRequest(data: Data()))
        assertSendable(try JSONDecoder().decode(OpenAIUpload.self, from: uploadResponseBody(
            id: "upload_1",
            status: "pending",
            fileJSON: "null"
        )))
        assertSendable(try JSONDecoder().decode(OpenAIUploadPart.self, from: uploadPartResponseBody(id: "part_1")))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func expectMissingUploadID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing upload ID")
        } catch OpenAIUploadError.missingUploadID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func requestJSON(_ request: OpenAIHTTPRequest) throws -> [String: Any] {
        let body = try #require(request.body)
        let value = try JSONSerialization.jsonObject(with: body)
        return try #require(value as? [String: Any])
    }

    private func uploadResponse(id: String, status: String, fileJSON: String) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: uploadResponseBody(id: id, status: status, fileJSON: fileJSON))
    }

    private func uploadResponseBody(id: String, status: String, fileJSON: String) -> Data {
        Data("""
        {
          "id": "\(id)",
          "bytes": 100,
          "created_at": 1713837200,
          "expires_at": 1713840800,
          "filename": "input.jsonl",
          "object": "upload",
          "purpose": "batch",
          "status": "\(status)",
          "file": \(fileJSON)
        }
        """.utf8)
    }

    private func uploadPartResponse(id: String) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: uploadPartResponseBody(id: id))
    }

    private func uploadPartResponseBody(id: String) -> Data {
        Data("""
        {
          "id": "\(id)",
          "created_at": 1713837201,
          "object": "upload.part",
          "upload_id": "upload_1"
        }
        """.utf8)
    }

    private func fileObjectJSON(id: String) -> String {
        """
        {
          "id": "\(id)",
          "bytes": 100,
          "created_at": 1713837200,
          "filename": "input.jsonl",
          "object": "file",
          "purpose": "batch",
          "status": "processed",
          "expires_at": 1713840800
        }
        """
    }
}
