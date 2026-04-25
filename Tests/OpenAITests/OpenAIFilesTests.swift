@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIFilesTests {
    @Test
    func filesUploadSendsMultipartFormWithBracketedExpiresAfterFieldsAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(fileObjectResponse(id: "file_upload", purpose: "batch"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let file = try await client.files.upload(OpenAIFileCreateRequest(
            file: OpenAIFileUpload(filename: "batch.jsonl", data: Data(#"{"custom_id":"1"}"#.utf8), contentType: "application/jsonl"),
            purpose: .batch,
            expiresAfter: OpenAIFileExpiresAfter(seconds: 3_600)
        ))

        #expect(file.id == "file_upload")
        #expect(file.bytes == 42)
        #expect(file.createdAt == 1_713_837_200)
        #expect(file.filename == "batch.jsonl")
        #expect(file.object == "file")
        #expect(file.purpose == .batch)
        #expect(file.status == .processed)
        #expect(file.expiresAt == 1_713_840_800)
        #expect(file.statusDetails == nil)

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/files")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=openai-swift-") == true)

        let body = String(decoding: try #require(request.body), as: UTF8.self)
        #expect(body.contains("Content-Disposition: form-data; name=\"file\"; filename=\"batch.jsonl\"\r\nContent-Type: application/jsonl\r\n\r\n"))
        #expect(body.contains(#"{"custom_id":"1"}"#))
        #expect(body.contains("Content-Disposition: form-data; name=\"purpose\"\r\n\r\nbatch\r\n"))
        #expect(body.contains("Content-Disposition: form-data; name=\"expires_after[anchor]\"\r\n\r\ncreated_at\r\n"))
        #expect(body.contains("Content-Disposition: form-data; name=\"expires_after[seconds]\"\r\n\r\n3600\r\n"))
        #expect(!body.contains("name=\"expires_after\""))
        #expect(!body.contains("\"expires_after\""))
    }

    @Test
    func filesNewAliasesUpload() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(fileObjectResponse(id: "file_new", purpose: "assistants"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let file = try await client.files.new(OpenAIFileCreateRequest(
            file: OpenAIFileUpload(filename: "assistant.txt", data: Data("hello".utf8)),
            purpose: .assistants
        ))

        #expect(file.id == "file_new")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/files")
    }

    @Test
    func filesGetListDeleteAndContentUseGoParityPathsAndHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(fileObjectResponse(id: "file_get", purpose: "assistants"))
        transport.enqueueResponse(fileListResponse())
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"{"id":"file_delete","deleted":true,"object":"file"}"#.utf8)
        ))
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [
                "Content-Type": "application/jsonl",
                "Content-Length": "11",
                "Content-Disposition": "attachment; filename=\"batch.jsonl\"",
                "X-Request-ID": "req_file_content",
            ],
            body: Data("hello world".utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let file = try await client.files.get("file_get")
        let page = try await client.files.list()
        let deleted = try await client.files.delete("file_delete")
        let content = try await client.files.content("file_content")

        #expect(file.id == "file_get")
        #expect(page.data.map(\.id) == ["file_1"])
        #expect(deleted == OpenAIFileDeleted(id: "file_delete", deleted: true, object: "file"))
        #expect(content.data == Data("hello world".utf8))
        #expect(content.contentType == "application/jsonl")
        #expect(content.contentLength == 11)
        #expect(content.filename == "batch.jsonl")
        #expect(content.requestID == "req_file_content")

        #expect(transport.requests.map(\.method) == ["GET", "GET", "DELETE", "GET"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/files/file_get",
            "https://api.openai.com/v1/files",
            "https://api.openai.com/v1/files/file_delete",
            "https://api.openai.com/v1/files/file_content/content",
        ])
        #expect(transport.requests[3].headers["Accept"] == "application/binary")
    }

    @Test
    func filesEmptyFileIDFailsBeforeTransport() async {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingFileID {
            _ = try await client.files.get("")
        }
        await expectMissingFileID {
            _ = try await client.files.delete("")
        }
        await expectMissingFileID {
            _ = try await client.files.content("")
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func filesEscapesFileIDAsSinglePathSegment() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = [
            "file/with/slash",
            "file with space",
            "file?query",
            "file#fragment",
            "file%percent",
        ]

        for id in ids {
            transport.enqueueResponse(fileObjectResponse(id: id, purpose: "assistants"))
            _ = try await client.files.get(id)
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/files/file%2Fwith%2Fslash",
            "https://api.openai.com/v1/files/file%20with%20space",
            "https://api.openai.com/v1/files/file%3Fquery",
            "https://api.openai.com/v1/files/file%23fragment",
            "https://api.openai.com/v1/files/file%25percent",
        ])
    }

    @Test
    func filesListEncodesQueryInStableOrderIncludingZeroLimit() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(fileListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.files.list(OpenAIFileListRequest(
            after: "file/previous?",
            limit: 0,
            order: .asc,
            purpose: .fineTune
        ))

        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/files?after=file%2Fprevious%3F&limit=0&order=asc&purpose=fine-tune")
    }

    @Test
    func filesListAutoPagingPreservesOriginalQueryAndOnlyOverridesAfter() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(fileListResponse(id: "file_1", lastID: "file_1", hasMore: true))
        transport.enqueueResponse(fileListResponse(id: "file_2", lastID: "file_2", hasMore: false))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        var ids: [String] = []
        for try await file in client.files.listAutoPaging(OpenAIFileListRequest(
            after: "file_start",
            limit: 2,
            order: .desc,
            purpose: .userData
        )) {
            ids.append(file.id)
        }

        #expect(ids == ["file_1", "file_2"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/files?after=file_start&limit=2&order=desc&purpose=user_data",
            "https://api.openai.com/v1/files?after=file_1&limit=2&order=desc&purpose=user_data",
        ])
    }

    @Test
    func fileStringRawRepresentablesEncodeAndDecodeAsJSONStringValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        #expect(String(decoding: try encoder.encode(OpenAIFilePurpose.evals), as: UTF8.self) == #""evals""#)
        #expect(String(decoding: try encoder.encode(OpenAIFileObjectPurpose.fineTuneResults), as: UTF8.self) == #""fine-tune-results""#)
        #expect(String(decoding: try encoder.encode(OpenAIFileObjectStatus.uploaded), as: UTF8.self) == #""uploaded""#)

        #expect(try decoder.decode(OpenAIFilePurpose.self, from: Data(#""evals""#.utf8)) == .evals)
        #expect(try decoder.decode(OpenAIFileObjectPurpose.self, from: Data(#""fine-tune-results""#.utf8)) == .fineTuneResults)
        #expect(try decoder.decode(OpenAIFileObjectStatus.self, from: Data(#""uploaded""#.utf8)) == .uploaded)
    }

    @Test
    func fileTypesAreSendable() throws {
        assertSendable(OpenAIFileError.missingFileID)
        assertSendable(OpenAIFilePurpose.evals)
        assertSendable(OpenAIFileObjectPurpose.fineTuneResults)
        assertSendable(OpenAIFileObjectStatus.uploaded)
        assertSendable(OpenAIFileCreateRequest(
            file: OpenAIFileUpload(filename: "data.jsonl", data: Data()),
            purpose: .batch,
            expiresAfter: OpenAIFileExpiresAfter(seconds: 3_600)
        ))
        assertSendable(OpenAIFileListRequest(after: "file_1", limit: 0, order: .asc, purpose: .vision))
        assertSendable(try JSONDecoder().decode(OpenAIFileObject.self, from: fileObjectResponseBody(id: "file_1", purpose: "batch")))
        assertSendable(try JSONDecoder().decode(OpenAIFileDeleted.self, from: Data(#"{"id":"file_1","deleted":true}"#.utf8)))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func expectMissingFileID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing file ID")
        } catch OpenAIFileError.missingFileID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func fileObjectResponse(id: String, purpose: String) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: fileObjectResponseBody(id: id, purpose: purpose))
    }

    private func fileListResponse(id: String = "file_1", lastID: String = "file_1", hasMore: Bool = false) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "object": "list",
              "data": [
                \(String(decoding: fileObjectResponseBody(id: id, purpose: "user_data"), as: UTF8.self))
              ],
              "first_id": "\(id)",
              "last_id": "\(lastID)",
              "has_more": \(hasMore)
            }
            """.utf8)
        )
    }

    private func fileObjectResponseBody(id: String, purpose: String) -> Data {
        Data("""
        {
          "id": "\(id)",
          "bytes": 42,
          "created_at": 1713837200,
          "filename": "batch.jsonl",
          "object": "file",
          "purpose": "\(purpose)",
          "status": "processed",
          "expires_at": 1713840800
        }
        """.utf8)
    }
}
