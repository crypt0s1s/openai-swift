import Foundation
import Testing

@testable import OpenAI

struct OpenAIFoundationsTests {
    private struct Item: Codable, Equatable, OpenAIIdentifiablePageItem {
        let id: String
    }

    private actor RecordingTransportState {
        var requests: [OpenAIHTTPRequest] = []
        var outcomes: [Outcome]

        init(_ outcomes: [Outcome]) {
            self.outcomes = outcomes
        }

        func next(for request: OpenAIHTTPRequest) throws -> OpenAIHTTPResponse {
            requests.append(request)

            guard !outcomes.isEmpty else {
                return OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
            }

            switch outcomes.removeFirst() {
            case .response(let response):
                return response
            case .error(let error):
                throw error
            }
        }

        func recordedRequests() -> [OpenAIHTTPRequest] {
            requests
        }
    }

    private enum Outcome: Sendable {
        case response(OpenAIHTTPResponse)
        case error(any Error & Sendable)
    }

    private struct RecordingTransport: OpenAITransport {
        let state: RecordingTransportState

        init(_ outcomes: [Outcome]) {
            self.state = RecordingTransportState(outcomes)
        }

        func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse {
            try await state.next(for: request)
        }

        func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
            AsyncThrowingStream { continuation in
                continuation.finish()
            }
        }

        func recordedRequests() async -> [OpenAIHTTPRequest] {
            await state.recordedRequests()
        }
    }

    private actor Counter {
        private var value = 0

        func increment() {
            value += 1
        }

        func currentValue() -> Int {
            value
        }
    }

    @Test
    func testCursorPageDecodesSnakeCaseFields() throws {
        let json = Data(
            """
            {"object":"list","data":[{"id":"item_1"}],"first_id":"item_1","last_id":"item_9","has_more":true}
            """.utf8
        )

        let page = try JSONDecoder().decode(OpenAICursorPage<Item>.self, from: json)

        #expect(page == OpenAICursorPage(object: "list", data: [Item(id: "item_1")], firstID: "item_1", lastID: "item_9", hasMore: true))
    }

    @Test
    func testCursorSequenceUsesExplicitLastIDBeforeLastItemID() async throws {
        let sequence = OpenAICursorPageSequence<Item> { cursor in
            if cursor == nil {
                return OpenAICursorPage(data: [Item(id: "item_1")], lastID: "explicit", hasMore: true)
            }

            #expect(cursor == "explicit")
            return OpenAICursorPage(data: [Item(id: "item_2")], hasMore: false)
        }

        var items: [Item] = []
        for try await item in sequence {
            items.append(item)
        }

        #expect(items == [Item(id: "item_1"), Item(id: "item_2")])
    }

    @Test
    func testCursorSequenceFallsBackToLastItemID() async throws {
        let sequence = OpenAICursorPageSequence<Item> { cursor in
            if cursor == nil {
                return OpenAICursorPage(data: [Item(id: "item_1"), Item(id: "item_2")], hasMore: true)
            }

            #expect(cursor == "item_2")
            return OpenAICursorPage(data: [Item(id: "item_3")], hasMore: false)
        }

        var items: [Item] = []
        for try await item in sequence {
            items.append(item)
        }

        #expect(items == [Item(id: "item_1"), Item(id: "item_2"), Item(id: "item_3")])
    }

    @Test
    func testCursorSequenceStopsOnEmptyDataAndNoCursor() async throws {
        let calls = Counter()
        let emptySequence = OpenAICursorPageSequence<Item> { _ in
            await calls.increment()
            return OpenAICursorPage(data: [], hasMore: true)
        }

        for try await _ in emptySequence {}

        #expect(await calls.currentValue() == 1)
    }

    @Test
    func testCursorSequencePropagatesLoaderError() async {
        struct LoaderError: Error, Equatable {}
        let sequence = OpenAICursorPageSequence<Item> { _ in
            throw LoaderError()
        }

        do {
            for try await _ in sequence {}
            Issue.record("Expected loader error")
        } catch is LoaderError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testQueryHelperEncodesBracketNamesAndValues() {
        let path = openAIPath(
            "responses",
            queryItems: [
                URLQueryItem(name: "metadata[owner]", value: "team one"),
                URLQueryItem(name: "after", value: "item/1?"),
            ]
        )

        #expect(path == "responses?metadata%5Bowner%5D=team%20one&after=item%2F1%3F")
    }

    @Test
    func testQueryHelperPreservesNoQueryAndAppendsExistingQuery() {
        #expect(openAIPath("models", queryItems: []) == "models")
        #expect(openAIPath("models?limit=1", queryItems: [URLQueryItem(name: "order", value: "desc")]) == "models?limit=1&order=desc")
    }

    @Test
    func testMultipartBuildsStableStringFileJSONAndClosingBoundary() throws {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test")
        builder.append("assistants", name: "purpose")
        builder.append(Data([0x01, 0x02]), name: "file", filename: "input.bin")
        try builder.appendJSON(["mode": "fast"], name: "metadata")

        let form = try builder.build()
        let body = String(decoding: form.body, as: UTF8.self)

        #expect(form.boundary == "boundary-test")
        #expect(form.contentType == "multipart/form-data; boundary=boundary-test")
        #expect(body.contains("--boundary-test\r\nContent-Disposition: form-data; name=\"purpose\"\r\n\r\nassistants\r\n"))
        #expect(body.contains("Content-Disposition: form-data; name=\"file\"; filename=\"input.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n\u{01}\u{02}\r\n"))
        #expect(body.contains("Content-Disposition: form-data; name=\"metadata\"\r\nContent-Type: application/json\r\n\r\n"))
        #expect(body.hasSuffix("--boundary-test--\r\n"))
    }

    @Test
    func testMultipartFileUploadUsesProvidedContentType() throws {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test")
        builder.append(OpenAIFileUpload(filename: "image.png", data: Data("png".utf8), contentType: "image/png"), name: "file")

        let body = String(decoding: try builder.build().body, as: UTF8.self)

        #expect(body.contains("filename=\"image.png\"\r\nContent-Type: image/png\r\n\r\npng\r\n"))
    }

    @Test
    func testMultipartRejectsCRLFInName() {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test")
        builder.append("assistants", name: "purpose\r\nX-Injected: true")

        #expect(throws: OpenAIMultipartFormError.invalidHeaderValue(field: "name")) {
            _ = try builder.build()
        }
    }

    @Test
    func testMultipartRejectsCRLFInFilename() {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test")
        builder.append(Data("data".utf8), name: "file", filename: "input.bin\nX-Injected: true")

        #expect(throws: OpenAIMultipartFormError.invalidHeaderValue(field: "filename")) {
            _ = try builder.build()
        }
    }

    @Test
    func testMultipartRejectsCRLFInContentType() {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test")
        builder.append(Data("data".utf8), name: "file", filename: "input.bin", contentType: "application/octet-stream\r\nX-Injected: true")

        #expect(throws: OpenAIMultipartFormError.invalidHeaderValue(field: "contentType")) {
            _ = try builder.build()
        }
    }

    @Test
    func testMultipartRejectsCRLFInBoundaryThroughBuilder() {
        var builder = OpenAIMultipartFormBuilder(boundary: "boundary-test\r\nX-Injected: true")
        builder.append("assistants", name: "purpose")

        #expect(throws: OpenAIMultipartFormError.invalidHeaderValue(field: "boundary")) {
            _ = try builder.build()
        }
    }

    @Test
    func testMultipartRejectsCRLFInBoundaryThroughDirectInitializer() {
        #expect(throws: OpenAIMultipartFormError.invalidHeaderValue(field: "boundary")) {
            _ = try OpenAIMultipartFormData(boundary: "boundary-test\nX-Injected: true", body: Data("body".utf8))
        }
    }

    @Test
    func testClientContentTypeOverrideReplacesCallerHeader() async throws {
        let form = try OpenAIMultipartFormData(boundary: "boundary", body: Data("body".utf8))
        let transport = RecordingTransport([.response(Self.okResponse())])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(
            method: "POST",
            path: "uploads",
            headers: ["content-type": "application/json"],
            body: form.body,
            contentType: form.contentType
        )

        let request = try #require(await transport.recordedRequests().first)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "multipart/form-data; boundary=boundary")
        #expect(request.headers["content-type"] == nil)
    }

    @Test
    func testClientJSONCompatibilityStillSetsJSONHeaders() async throws {
        let transport = RecordingTransport([.response(Self.okResponse())])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(method: "POST", path: "responses", body: Data("{}".utf8))

        let request = try #require(await transport.recordedRequests().first)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func testBinaryResponseParsesMetadataCaseInsensitively() async throws {
        let transport = RecordingTransport([
            .response(
                OpenAIHTTPResponse(
                    statusCode: 200,
                    headers: [
                        "CONTENT-TYPE": "image/png",
                        "content-length": "3",
                        "Content-Disposition": "attachment; filename=\"result.png\"",
                        "X-REQUEST-ID": "req_123",
                    ],
                    body: Data("PNG".utf8)
                )
            )
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.sendBinary(method: "GET", path: "files/file_1/content")
        let request = try #require(await transport.recordedRequests().first)

        #expect(request.headers["Accept"] == "application/octet-stream")
        #expect(response.data == Data("PNG".utf8))
        #expect(response.contentType == "image/png")
        #expect(response.contentLength == 3)
        #expect(response.filename == "result.png")
        #expect(response.requestID == "req_123")
        #expect(response.headers["CONTENT-TYPE"] == "image/png")
    }

    @Test
    func testBinaryRequestUsesProvidedContentType() async throws {
        let transport = RecordingTransport([.response(Self.okResponse())])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.sendBinary(
            method: "POST",
            path: "audio/speech",
            body: Data("input".utf8),
            contentType: "text/plain"
        )

        let request = try #require(await transport.recordedRequests().first)
        #expect(request.headers["Accept"] == "application/octet-stream")
        #expect(request.headers["Content-Type"] == "text/plain")
    }

    @Test
    func testBinaryFilenameStarTakesPrecedence() async throws {
        let transport = RecordingTransport([
            .response(
                OpenAIHTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Disposition": "attachment; filename=\"fallback.txt\"; filename*=UTF-8''report%20final.txt"],
                    body: Data()
                )
            )
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.sendBinary(method: "GET", path: "files/file_1/content")

        #expect(response.filename == "report final.txt")
    }

    @Test
    func testBinaryQuotedFilenameCanContainSemicolon() async throws {
        let transport = RecordingTransport([
            .response(
                OpenAIHTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Disposition": "attachment; filename=\"report; final.txt\""],
                    body: Data()
                )
            )
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.sendBinary(method: "GET", path: "files/file_1/content")

        #expect(response.filename == "report; final.txt")
    }

    @Test
    func testBinaryUnclosedQuotedFilenameReturnsNil() async throws {
        let transport = RecordingTransport([
            .response(
                OpenAIHTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Disposition": "attachment; filename=\"report; final.txt"],
                    body: Data()
                )
            )
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.sendBinary(method: "GET", path: "files/file_1/content")

        #expect(response.filename == nil)
    }

    @Test
    func testBinaryMalformedDispositionDoesNotInventFilename() async throws {
        let transport = RecordingTransport([
            .response(OpenAIHTTPResponse(statusCode: 200, headers: ["Content-Disposition": "attachment; filename="], body: Data()))
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.sendBinary(method: "GET", path: "files/file_1/content")

        #expect(response.filename == nil)
    }

    @Test
    func testBinaryNon2xxThrowsStatusError() async throws {
        let transport = RecordingTransport([
            .response(OpenAIHTTPResponse(statusCode: 404, headers: ["x-request-id": "req_missing"], body: Data("missing".utf8)))
        ])
        let client = OpenAIClient(configuration: OpenAIConfiguration(apiKey: "key", maxRetries: 0), transport: transport)

        do {
            _ = try await client.sendBinary(method: "GET", path: "files/missing/content")
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 404)
            #expect(error.requestID == "req_missing")
            #expect(error.body == Data("missing".utf8))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private static func okResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
    }
}
