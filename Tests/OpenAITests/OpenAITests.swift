@testable import OpenAI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

struct OpenAITests {
    private final class LockedValue<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Value

        init(_ value: Value) {
            self.value = value
        }

        func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
            lock.lock()
            defer { lock.unlock() }

            return try body(&value)
        }
    }

    private final class TestURLProtocol: URLProtocol {
        typealias Handler = @Sendable (URLRequest) throws -> (URLResponse, Data)

        static let handlerKey = "X-OpenAI-Test-Handler-ID"
        private static let handlers = LockedValue<[String: Handler]>([:])

        static func register(_ handler: @escaping Handler) -> String {
            let id = UUID().uuidString
            handlers.withLock { handlers in
                handlers[id] = handler
            }
            return id
        }

        static func unregister(_ id: String) {
            handlers.withLock { handlers in
                handlers[id] = nil
            }
        }

        override class func canInit(with request: URLRequest) -> Bool {
            request.value(forHTTPHeaderField: handlerKey) != nil
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            guard let id = request.value(forHTTPHeaderField: Self.handlerKey) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }

            let handler = Self.handlers.withLock { handlers in
                handlers[id]
            }

            guard let handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }

            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private struct LocalTransport: OpenAITransport {
        let response: OpenAIHTTPResponse

        func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse {
            response
        }

        func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
            AsyncThrowingStream { continuation in
                continuation.finish()
            }
        }
    }

    private actor RequestRecorder {
        private var requests: [OpenAIHTTPRequest] = []

        func record(_ request: OpenAIHTTPRequest) {
            requests.append(request)
        }

        func recordedRequests() -> [OpenAIHTTPRequest] {
            requests
        }
    }

    private struct RecordingTransport: OpenAITransport {
        let response: OpenAIHTTPResponse
        let recorder = RequestRecorder()

        func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse {
            await recorder.record(request)
            return response
        }

        func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
            AsyncThrowingStream { continuation in
                continuation.finish()
            }
        }

        func recordedRequests() async -> [OpenAIHTTPRequest] {
            await recorder.recordedRequests()
        }
    }

    @Test
    func testHTTPValueTypesCanBeConstructedPublicly() throws {
        let url = try #require(URL(string: "https://api.openai.com/v1/responses"))
        let requestBody = Data("request".utf8)
        let responseBody = Data("response".utf8)
        let chunkData = Data("chunk".utf8)

        let request = OpenAIHTTPRequest(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: requestBody
        )
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["x-request-id": "req_123"],
            body: responseBody
        )
        let chunk = OpenAIStreamChunk(data: chunkData)

        #expect(request.method == "POST")
        #expect(request.url == url)
        #expect(request.headers == ["Content-Type": "application/json"])
        #expect(request.body == requestBody)
        #expect(response.statusCode == 200)
        #expect(response.headers == ["x-request-id": "req_123"])
        #expect(response.body == responseBody)
        #expect(chunk.data == chunkData)
    }

    @Test
    func testRequestIDExtractsLowercaseHeader() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["x-request-id": "req_lower"],
            body: Data()
        )

        #expect(response.requestID == "req_lower")
    }

    @Test
    func testRequestIDExtractsMixedCaseHeader() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["X-Request-ID": "req_mixed"],
            body: Data()
        )

        #expect(response.requestID == "req_mixed")
    }

    @Test
    func testRequestIDDoesNotFoldNonASCIIHeaderName() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["X-Request-\u{0130}D": "req_non_ascii"],
            body: Data()
        )

        #expect(response.requestID == nil)
    }

    @Test
    func testAPIStatusErrorMakeDecodesStandardErrorPayload() {
        let body = Data(#"{"error":{"message":"bad","type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        #expect(statusError.statusCode == 400)
        #expect(statusError.response == response)
        #expect(statusError.body == body)
        #expect(statusError.error == OpenAIError(
            message: "bad",
            type: "invalid_request_error",
            param: nil,
            code: "x"
        ))
    }

    @Test
    func testAPIStatusErrorMakeReturnsNilErrorForInvalidJSONAndPreservesRawBody() {
        let body = Data("not-json".utf8)
        let response = OpenAIHTTPResponse(statusCode: 500, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        #expect(statusError.error == nil)
        #expect(statusError.statusCode == 500)
        #expect(statusError.body == body)
    }

    @Test
    func testAPIStatusErrorMakeReturnsNilErrorForMissingMessageAndPreservesRawBody() {
        let body = Data(#"{"error":{"type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        #expect(statusError.error == nil)
        #expect(statusError.body == body)
    }

    @Test
    func testAPIStatusErrorMakeReturnsNilErrorForNullMessageAndPreservesRawBody() {
        let body = Data(#"{"error":{"message":null,"type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        #expect(statusError.error == nil)
        #expect(statusError.body == body)
    }

    @Test
    func testAPIStatusErrorCopiesRequestID() {
        let response = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["X-Request-ID": "req_status"],
            body: Data()
        )

        let statusError = OpenAIAPIStatusError.make(from: response)

        #expect(statusError.requestID == "req_status")
    }

    @Test
    func testSSEParserDispatchesMultilineDataAndComments() throws {
        var parser = OpenAISSEParser()

        let chunks = try parser.append(Data(
            ": ignored\nevent: response.output_text.delta\ndata: {\"type\":\"response.output_text.delta\",\ndata: \"delta\":\"Hi\"}\n\n"
                .utf8
        ))

        #expect(chunks.count == 1)
        #expect(chunks.first?.event == "response.output_text.delta")
        #expect(String(decoding: chunks.first?.data ?? Data(), as: UTF8.self) == "{\"type\":\"response.output_text.delta\",\n\"delta\":\"Hi\"}")
    }

    @Test
    func testSSEParserStripsOnlyOneOptionalSpaceAfterColon() throws {
        var parser = OpenAISSEParser()

        let chunks = try parser.append(Data("data:  leading\n\n".utf8))

        #expect(String(decoding: chunks.first?.data ?? Data(), as: UTF8.self) == " leading")
    }

    @Test
    func testSSEParserDispatchesFinalFrameAtEOF() throws {
        var parser = OpenAISSEParser()

        let chunks = try parser.append(Data("data: eof".utf8))
        #expect(chunks.isEmpty)

        let finalChunks = try parser.finish()
        #expect(String(decoding: finalChunks.first?.data ?? Data(), as: UTF8.self) == "eof")
    }

    @Test
    func testLocalTransportConformanceSendsConfiguredResponse() async throws {
        let url = try #require(URL(string: "https://api.openai.com/v1/responses"))
        let configuredResponse = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["x-request-id": "req_transport"],
            body: Data("ok".utf8)
        )
        let transport: OpenAITransport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        #expect(response == configuredResponse)
    }

    @Test
    func testLocalTransportReturnsRaw429ResponseWithoutThrowingOrDecoding() async throws {
        let url = try #require(URL(string: "https://api.openai.com/v1/responses"))
        let rawBody = Data("rate-limited".utf8)
        let configuredResponse = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["x-request-id": "req_429"],
            body: rawBody
        )
        let transport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "POST", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        #expect(response.statusCode == 429)
        #expect(response.headers == ["x-request-id": "req_429"])
        #expect(response.body == rawBody)
        #expect(response == configuredResponse)
    }

    @Test
    func testLocalTransportStreamFinishesWithZeroChunks() async throws {
        let url = try #require(URL(string: "https://api.openai.com/v1/responses"))
        let configuredResponse = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)
        var chunks: [OpenAIStreamChunk] = []

        for try await chunk in transport.stream(request) {
            chunks.append(chunk)
        }

        #expect(chunks.isEmpty)
    }

    @Test
    func testConfigurationDefaultInitializerUsesDefaultBaseURL() throws {
        let configuration = OpenAIConfiguration(apiKey: "key")

        #expect(configuration.baseURL == OpenAIConfiguration.defaultBaseURL)
        #expect(configuration.baseURL.absoluteString == "https://api.openai.com/v1/")
    }

    @Test
    func testConfigurationNormalizesPathlessHost() throws {
        let url = try #require(URL(string: "https://example.test"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        #expect(configuration.baseURL.absoluteString == "https://example.test/")
    }

    @Test
    func testConfigurationNormalizesPath() throws {
        let url = try #require(URL(string: "https://example.test/v1"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        #expect(configuration.baseURL.absoluteString == "https://example.test/v1/")
    }

    @Test
    func testConfigurationLeavesAlreadyNormalizedPathUnchanged() throws {
        let url = try #require(URL(string: "https://example.test/v1/"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        #expect(configuration.baseURL == url)
    }

    @Test
    func testConfigurationPreservesPercentEncodedPath() throws {
        let url = try #require(URL(string: "https://example.test/api%20root"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        #expect(configuration.baseURL.absoluteString == "https://example.test/api%20root/")
    }

    @Test
    func testConfigurationPreservesQueryAndFragment() throws {
        let url = try #require(URL(string: "https://example.test/api?x=1#frag"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        #expect(configuration.baseURL.absoluteString == "https://example.test/api/?x=1#frag")
    }

    @Test
    func testConfigurationPreservesCredentialsAndScope() throws {
        let configuration = OpenAIConfiguration(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123"
        )

        #expect(configuration.apiKey == "key")
        #expect(configuration.organization == "org_123")
        #expect(configuration.project == "proj_123")
    }

    @Test
    func testConfigurationDefaultsOrganizationAndProjectToNil() {
        let configuration = OpenAIConfiguration(apiKey: "key")

        #expect(configuration.organization == nil)
        #expect(configuration.project == nil)
    }

    @Test
    func testConfigurationEquatableIncludesFields() throws {
        let baseURL = try #require(URL(string: "https://example.test/v1"))
        let configuration = OpenAIConfiguration(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123"
        )
        let same = OpenAIConfiguration(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123"
        )
        let different = OpenAIConfiguration(
            apiKey: "other",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123"
        )

        #expect(configuration == same)
        #expect(configuration != different)
    }

    @Test
    func testStage2TypesAreSendable() throws {
        let url = try #require(URL(string: "https://api.openai.com/v1/responses"))

        assertSendable(OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil))
        assertSendable(OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))
        assertSendable(OpenAIStreamChunk(data: Data()))
        assertSendable(OpenAITransportError.invalidResponse)
        assertSendable(OpenAIError(message: "bad", type: nil, param: nil, code: nil))
        assertSendable(OpenAIAPIStatusError(
            statusCode: 400,
            response: OpenAIHTTPResponse(statusCode: 400, headers: [:], body: Data()),
            error: nil,
            requestID: nil,
            body: Data()
        ))
        assertSendable(OpenAIConfiguration(apiKey: "key"))
    }

    @Test
    func testClientAPIKeyInitializerStoresConfiguration() throws {
        let baseURL = try #require(URL(string: "https://example.test/api"))
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let client = OpenAIClient(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        #expect(client.configuration == OpenAIConfiguration(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123"
        ))
    }

    @Test
    func testClientConfigurationInitializerStoresConfiguration() throws {
        let baseURL = try #require(URL(string: "https://example.test/custom"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: baseURL)
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))

        let client = OpenAIClient(configuration: configuration, transport: transport)

        #expect(client.configuration == configuration)
    }

    @Test
    func testClientIsSendable() {
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))

        assertSendable(OpenAIClient(apiKey: "key", transport: transport))
    }

    @Test
    func testClientJoinsTrailingSlashBaseWithPathWithoutSlash() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1/", path: "responses")

        #expect(request.url.absoluteString == "https://example.test/v1/responses")
    }

    @Test
    func testClientJoinsNormalizedBaseWithoutTrailingSlashFromConfiguration() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1", path: "responses")

        #expect(request.url.absoluteString == "https://example.test/v1/responses")
    }

    @Test
    func testClientJoinsPathWithLeadingSlash() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1/", path: "/responses")

        #expect(request.url.absoluteString == "https://example.test/v1/responses")
    }

    @Test
    func testClientPreservesNestedBasePath() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/root/v1/", path: "responses")

        #expect(request.url.absoluteString == "https://example.test/root/v1/responses")
    }

    @Test
    func testClientPreservesBaseQueryAndAppendsPathQueryAfterIt() async throws {
        let request = try await recordedRequest(
            baseURL: "https://example.test/v1?api-version=1#discard",
            path: "/responses?limit=1&after=abc"
        )

        #expect(request.url.absoluteString == "https://example.test/v1/responses?api-version=1&limit=1&after=abc")
        #expect(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.fragment == nil)
    }

    @Test
    func testClientPreservesPercentEncodedPathContent() async throws {
        let request = try await recordedRequest(
            baseURL: "https://example.test/api%20root/",
            path: "files%2Ffine"
        )

        #expect(request.url.absoluteString == "https://example.test/api%20root/files%2Ffine")
    }

    @Test
    func testClientAppliesManagedHeadersAndPreservesNonConflictingCallerHeader() async throws {
        let body = Data("{}".utf8)
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.send(
            method: "POST",
            path: "responses",
            headers: ["X-Custom-Header": "kept"],
            body: body
        )

        let requests = await transport.recordedRequests()
        let request = try #require(requests.first)
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["X-Custom-Header"] == "kept")
    }

    @Test
    func testClientReplacesConflictingCallerHeadersWithCanonicalManagedHeadersOnly() async throws {
        let body = Data("{}".utf8)
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.send(
            method: "POST",
            path: "responses",
            headers: [
                "authorization": "Bearer wrong",
                "OPENAI-ORGANIZATION": "wrong_org",
                "openai-project": "wrong_project",
                "accept": "text/plain",
                "content-type": "text/plain",
            ],
            body: body
        )

        let requests = await transport.recordedRequests()
        let request = try #require(requests.first)
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["authorization"] == nil)
        #expect(request.headers["OPENAI-ORGANIZATION"] == nil)
        #expect(request.headers["openai-project"] == nil)
        #expect(request.headers["accept"] == nil)
        #expect(request.headers["content-type"] == nil)
    }

    @Test
    func testClientDoesNotSetContentTypeWhenBodyIsNil() async throws {
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(method: "GET", path: "models", headers: ["content-type": "text/plain"], body: nil)

        let requests = await transport.recordedRequests()
        let request = try #require(requests.first)
        #expect(request.headers["Content-Type"] == nil)
        #expect(request.headers["content-type"] == nil)
    }

    @Test
    func testClientMissingAPIKeyThrowsBeforeSending() async throws {
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(configuration: OpenAIConfiguration(apiKey: ""), transport: transport)

        do {
            _ = try await client.send(method: "GET", path: "models")
            Issue.record("Expected missing API key error")
        } catch let error as OpenAIClient.OpenAIClientError {
            #expect(error == .missingAPIKey)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        let requests = await transport.recordedRequests()
        #expect(requests.isEmpty)
    }

    @Test
    func testClientReturnsExactRaw2xxResponse() async throws {
        let rawBody = Data(#"{"opaque":true}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 204, headers: ["x-response": "raw"], body: rawBody)
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let result = try await client.send(method: "POST", path: "responses", body: Data("{}".utf8))

        #expect(result == response)
    }

    @Test
    func testClientThrowsStatusErrorForNon2xxPreservingResponseBodyRequestIDAndDecodedError() async throws {
        let body = Data(#"{"error":{"message":"bad request","type":"invalid_request_error","param":"input","code":"bad_input"}}"#.utf8)
        let response = OpenAIHTTPResponse(
            statusCode: 400,
            headers: ["X-Request-ID": "req_123"],
            body: body
        )
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.send(method: "POST", path: "responses", body: Data("{}".utf8))
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 400)
            #expect(error.response == response)
            #expect(error.body == body)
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
    func testURLSessionTransportSendsMethodURLHeadersAndBody() async throws {
        let url = try #require(URL(string: "https://example.test/v1/responses"))
        let body = Data(#"{"input":"hello"}"#.utf8)
        let capturedRequest = LockedValue<URLRequest?>(nil)
        let (transport, cleanup) = makeURLSessionTransport { request in
            capturedRequest.withLock { captured in
                captured = request
            }
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [:]
            ))
            return (response, Data())
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(
            method: "POST",
            url: url,
            headers: ["Authorization": "Bearer key", "Content-Type": "application/json"],
            body: body
        )

        _ = try await transport.send(request)

        let recorded = try #require(capturedRequest.withLock { $0 })
        #expect(recorded.httpMethod == "POST")
        #expect(recorded.url == url)
        #expect(recorded.value(forHTTPHeaderField: "Authorization") == "Bearer key")
        #expect(recorded.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(recorded.httpBodyStreamData() == body)
    }

    @Test
    func testURLSessionTransportReturnsRaw429ResponseWithoutThrowing() async throws {
        let url = try #require(URL(string: "https://example.test/v1/responses"))
        let body = Data("rate-limited".utf8)
        let (transport, cleanup) = makeURLSessionTransport { _ in
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["X-Request-ID": "req_429"]
            ))
            return (response, body)
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "POST", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        #expect(response.statusCode == 429)
        #expect(response.body == body)
        #expect(response.requestID == "req_429")
    }

    @Test
    func testURLSessionTransportCapturesResponseHeadersAndBody() async throws {
        let url = try #require(URL(string: "https://example.test/v1/models"))
        let body = Data(#"{"ok":true}"#.utf8)
        let (transport, cleanup) = makeURLSessionTransport { _ in
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["X-Request-ID": "req_201", "Retry-After": "3"]
            ))
            return (response, body)
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        #expect(response.statusCode == 201)
        #expect(response.headers["X-Request-ID"] == "req_201")
        #expect(response.headers["Retry-After"] == "3")
        #expect(response.body == body)
    }

    @Test
    func testURLSessionTransportPropagatesURLSessionError() async throws {
        let url = try #require(URL(string: "https://example.test/v1/models"))
        let (transport, cleanup) = makeURLSessionTransport { _ in
            throw URLError(.notConnectedToInternet)
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        do {
            _ = try await transport.send(request)
            Issue.record("Expected URLSession error")
        } catch let error as URLError {
            #expect(error.code == .notConnectedToInternet)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testURLSessionTransportMapsNonHTTPResponseToInvalidResponse() async throws {
        let url = try #require(URL(string: "https://example.test/v1/models"))
        let (transport, cleanup) = makeURLSessionTransport { _ in
            (URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil), Data())
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        do {
            _ = try await transport.send(request)
            Issue.record("Expected invalid response")
        } catch let error as OpenAITransportError {
            #expect(error == .invalidResponse)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testURLSessionTransportAppliesRequestTimeout() async throws {
        let url = try #require(URL(string: "https://example.test/v1/models"))
        let (transport, cleanup) = makeURLSessionTransport { request in
            #expect(request.timeoutInterval == 0.25)
            return (
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data()
            )
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil, timeout: 0.25)

        let response = try await transport.send(request)

        #expect(response.statusCode == 200)
    }

    @Test
    func testURLSessionTransportMapsTimedOutURLError() async throws {
        let url = try #require(URL(string: "https://example.test/v1/models"))
        let (transport, cleanup) = makeURLSessionTransport { _ in
            throw URLError(.timedOut)
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil, timeout: 0.25)

        do {
            _ = try await transport.send(request)
            Issue.record("Expected timed out error")
        } catch let error as OpenAITransportError {
            #expect(error == .requestTimedOut)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testURLSessionTransportStreamParsesSSEFrames() async throws {
        let url = try #require(URL(string: "https://example.test/v1/responses"))
        let (transport, cleanup) = makeURLSessionTransport { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (
                response,
                Data("""
event: response.output_text.delta
data: {"type":"response.output_text.delta","delta":"Hi"}

data: [DONE]

""".utf8)
            )
        }
        defer { cleanup() }
        let request = OpenAIHTTPRequest(method: "POST", url: url, headers: ["Accept": "text/event-stream"], body: nil)

        var chunks: [OpenAIStreamChunk] = []
        for try await chunk in transport.stream(request) {
            chunks.append(chunk)
        }

        #expect(chunks.count == 2)
        #expect(chunks.first?.event == "response.output_text.delta")
        #expect(String(decoding: chunks.first?.data ?? Data(), as: UTF8.self) == #"{"type":"response.output_text.delta","delta":"Hi"}"#)
        #expect(String(decoding: chunks.last?.data ?? Data(), as: UTF8.self) == "[DONE]")
    }

    @Test
    func testURLSessionBackedResponsesStreamingIgnoresFramesAfterDone() async throws {
        let url = try #require(URL(string: "https://example.test/v1/responses"))
        let (transport, cleanup) = makeURLSessionTransport { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (
                response,
                Data("""
data: {"type":"response.output_text.delta","delta":"Hi"}

data: [DONE]

data: {"type":"response.output_text.delta","delta":"ignored"}

""".utf8)
            )
        }
        defer { cleanup() }
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", baseURL: try #require(URL(string: "https://example.test/v1"))),
            transport: transport
        )

        var events: [OpenAIResponseStreamEvent] = []
        for try await event in client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ) {
            events.append(event)
        }

        #expect(events.map(\.delta) == ["Hi"])
    }

    @Test
    func testStage6TypesAreSendable() {
        assertSendable(URLSessionOpenAITransport())
        assertSendable(OpenAITransportError.streamingUnsupported)
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func recordedRequest(baseURL: String, path: String) async throws -> OpenAIHTTPRequest {
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let url = try #require(URL(string: baseURL))
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", baseURL: url),
            transport: transport
        )

        _ = try await client.send(method: "GET", path: path)

        let requests = await transport.recordedRequests()
        return try #require(requests.first)
    }

    private func makeURLSessionTransport(
        handler: @escaping TestURLProtocol.Handler
    ) -> (URLSessionOpenAITransport, () -> Void) {
        let id = TestURLProtocol.register(handler)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TestURLProtocol.self]
        configuration.httpAdditionalHeaders = [TestURLProtocol.handlerKey: id]
        let session = URLSession(configuration: configuration)
        let cleanup = {
            TestURLProtocol.unregister(id)
            session.invalidateAndCancel()
        }

        return (URLSessionOpenAITransport(session: session), cleanup)
    }
}

private extension URLRequest {
    func httpBodyStreamData() -> Data? {
        guard let stream = httpBodyStream else {
            return httpBody
        }

        stream.open()
        defer { stream.close() }

        var data = Data()
        let bufferSize = 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)

        while stream.hasBytesAvailable {
            let readCount = stream.read(&buffer, maxLength: bufferSize)
            if readCount < 0 {
                return nil
            }
            if readCount == 0 {
                break
            }
            data.append(buffer, count: readCount)
        }

        return data
    }
}
