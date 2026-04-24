@testable import OpenAI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest

final class OpenAITests: XCTestCase {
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

    func testHTTPValueTypesCanBeConstructedPublicly() throws {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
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

        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url, url)
        XCTAssertEqual(request.headers, ["Content-Type": "application/json"])
        XCTAssertEqual(request.body, requestBody)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.headers, ["x-request-id": "req_123"])
        XCTAssertEqual(response.body, responseBody)
        XCTAssertEqual(chunk.data, chunkData)
    }

    func testRequestIDExtractsLowercaseHeader() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["x-request-id": "req_lower"],
            body: Data()
        )

        XCTAssertEqual(response.requestID, "req_lower")
    }

    func testRequestIDExtractsMixedCaseHeader() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["X-Request-ID": "req_mixed"],
            body: Data()
        )

        XCTAssertEqual(response.requestID, "req_mixed")
    }

    func testRequestIDDoesNotFoldNonASCIIHeaderName() {
        let response = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["X-Request-\u{0130}D": "req_non_ascii"],
            body: Data()
        )

        XCTAssertNil(response.requestID)
    }

    func testAPIStatusErrorMakeDecodesStandardErrorPayload() {
        let body = Data(#"{"error":{"message":"bad","type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        XCTAssertEqual(statusError.statusCode, 400)
        XCTAssertEqual(statusError.response, response)
        XCTAssertEqual(statusError.body, body)
        XCTAssertEqual(statusError.error, OpenAIError(
            message: "bad",
            type: "invalid_request_error",
            param: nil,
            code: "x"
        ))
    }

    func testAPIStatusErrorMakeReturnsNilErrorForInvalidJSONAndPreservesRawBody() {
        let body = Data("not-json".utf8)
        let response = OpenAIHTTPResponse(statusCode: 500, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        XCTAssertNil(statusError.error)
        XCTAssertEqual(statusError.statusCode, 500)
        XCTAssertEqual(statusError.body, body)
    }

    func testAPIStatusErrorMakeReturnsNilErrorForMissingMessageAndPreservesRawBody() {
        let body = Data(#"{"error":{"type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        XCTAssertNil(statusError.error)
        XCTAssertEqual(statusError.body, body)
    }

    func testAPIStatusErrorMakeReturnsNilErrorForNullMessageAndPreservesRawBody() {
        let body = Data(#"{"error":{"message":null,"type":"invalid_request_error","param":null,"code":"x"}}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 400, headers: [:], body: body)

        let statusError = OpenAIAPIStatusError.make(from: response)

        XCTAssertNil(statusError.error)
        XCTAssertEqual(statusError.body, body)
    }

    func testAPIStatusErrorCopiesRequestID() {
        let response = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["X-Request-ID": "req_status"],
            body: Data()
        )

        let statusError = OpenAIAPIStatusError.make(from: response)

        XCTAssertEqual(statusError.requestID, "req_status")
    }

    func testLocalTransportConformanceSendsConfiguredResponse() async throws {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let configuredResponse = OpenAIHTTPResponse(
            statusCode: 200,
            headers: ["x-request-id": "req_transport"],
            body: Data("ok".utf8)
        )
        let transport: OpenAITransport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        XCTAssertEqual(response, configuredResponse)
    }

    func testLocalTransportReturnsRaw429ResponseWithoutThrowingOrDecoding() async throws {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let rawBody = Data("rate-limited".utf8)
        let configuredResponse = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["x-request-id": "req_429"],
            body: rawBody
        )
        let transport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "POST", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        XCTAssertEqual(response.statusCode, 429)
        XCTAssertEqual(response.headers, ["x-request-id": "req_429"])
        XCTAssertEqual(response.body, rawBody)
        XCTAssertEqual(response, configuredResponse)
    }

    func testLocalTransportStreamFinishesWithZeroChunks() async throws {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let configuredResponse = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = LocalTransport(response: configuredResponse)
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)
        var chunks: [OpenAIStreamChunk] = []

        for try await chunk in transport.stream(request) {
            chunks.append(chunk)
        }

        XCTAssertTrue(chunks.isEmpty)
    }

    func testConfigurationDefaultInitializerUsesDefaultBaseURL() throws {
        let configuration = OpenAIConfiguration(apiKey: "key")

        XCTAssertEqual(configuration.baseURL, OpenAIConfiguration.defaultBaseURL)
        XCTAssertEqual(configuration.baseURL.absoluteString, "https://api.openai.com/v1/")
    }

    func testConfigurationNormalizesPathlessHost() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        XCTAssertEqual(configuration.baseURL.absoluteString, "https://example.test/")
    }

    func testConfigurationNormalizesPath() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        XCTAssertEqual(configuration.baseURL.absoluteString, "https://example.test/v1/")
    }

    func testConfigurationLeavesAlreadyNormalizedPathUnchanged() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        XCTAssertEqual(configuration.baseURL, url)
    }

    func testConfigurationPreservesPercentEncodedPath() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/api%20root"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        XCTAssertEqual(configuration.baseURL.absoluteString, "https://example.test/api%20root/")
    }

    func testConfigurationPreservesQueryAndFragment() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/api?x=1#frag"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: url)

        XCTAssertEqual(configuration.baseURL.absoluteString, "https://example.test/api/?x=1#frag")
    }

    func testConfigurationPreservesCredentialsAndScope() throws {
        let configuration = OpenAIConfiguration(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123"
        )

        XCTAssertEqual(configuration.apiKey, "key")
        XCTAssertEqual(configuration.organization, "org_123")
        XCTAssertEqual(configuration.project, "proj_123")
    }

    func testConfigurationDefaultsOrganizationAndProjectToNil() {
        let configuration = OpenAIConfiguration(apiKey: "key")

        XCTAssertNil(configuration.organization)
        XCTAssertNil(configuration.project)
    }

    func testConfigurationEquatableIncludesFields() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://example.test/v1"))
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

        XCTAssertEqual(configuration, same)
        XCTAssertNotEqual(configuration, different)
    }

    func testStage2TypesAreSendable() throws {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))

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

    func testClientAPIKeyInitializerStoresConfiguration() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://example.test/api"))
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let client = OpenAIClient(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        XCTAssertEqual(client.configuration, OpenAIConfiguration(
            apiKey: "key",
            baseURL: baseURL,
            organization: "org_123",
            project: "proj_123"
        ))
    }

    func testClientConfigurationInitializerStoresConfiguration() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://example.test/custom"))
        let configuration = OpenAIConfiguration(apiKey: "key", baseURL: baseURL)
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))

        let client = OpenAIClient(configuration: configuration, transport: transport)

        XCTAssertEqual(client.configuration, configuration)
    }

    func testClientIsSendable() {
        let transport = RecordingTransport(response: OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data()))

        assertSendable(OpenAIClient(apiKey: "key", transport: transport))
    }

    func testClientJoinsTrailingSlashBaseWithPathWithoutSlash() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1/", path: "responses")

        XCTAssertEqual(request.url.absoluteString, "https://example.test/v1/responses")
    }

    func testClientJoinsNormalizedBaseWithoutTrailingSlashFromConfiguration() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1", path: "responses")

        XCTAssertEqual(request.url.absoluteString, "https://example.test/v1/responses")
    }

    func testClientJoinsPathWithLeadingSlash() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/v1/", path: "/responses")

        XCTAssertEqual(request.url.absoluteString, "https://example.test/v1/responses")
    }

    func testClientPreservesNestedBasePath() async throws {
        let request = try await recordedRequest(baseURL: "https://example.test/root/v1/", path: "responses")

        XCTAssertEqual(request.url.absoluteString, "https://example.test/root/v1/responses")
    }

    func testClientPreservesBaseQueryAndAppendsPathQueryAfterIt() async throws {
        let request = try await recordedRequest(
            baseURL: "https://example.test/v1?api-version=1#discard",
            path: "/responses?limit=1&after=abc"
        )

        XCTAssertEqual(request.url.absoluteString, "https://example.test/v1/responses?api-version=1&limit=1&after=abc")
        XCTAssertNil(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.fragment)
    }

    func testClientPreservesPercentEncodedPathContent() async throws {
        let request = try await recordedRequest(
            baseURL: "https://example.test/api%20root/",
            path: "files%2Ffine"
        )

        XCTAssertEqual(request.url.absoluteString, "https://example.test/api%20root/files%2Ffine")
    }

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
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.headers["Authorization"], "Bearer key")
        XCTAssertEqual(request.headers["OpenAI-Organization"], "org_123")
        XCTAssertEqual(request.headers["OpenAI-Project"], "proj_123")
        XCTAssertEqual(request.headers["Accept"], "application/json")
        XCTAssertEqual(request.headers["Content-Type"], "application/json")
        XCTAssertEqual(request.headers["X-Custom-Header"], "kept")
    }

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
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.headers["Authorization"], "Bearer key")
        XCTAssertEqual(request.headers["OpenAI-Organization"], "org_123")
        XCTAssertEqual(request.headers["OpenAI-Project"], "proj_123")
        XCTAssertEqual(request.headers["Accept"], "application/json")
        XCTAssertEqual(request.headers["Content-Type"], "application/json")
        XCTAssertNil(request.headers["authorization"])
        XCTAssertNil(request.headers["OPENAI-ORGANIZATION"])
        XCTAssertNil(request.headers["openai-project"])
        XCTAssertNil(request.headers["accept"])
        XCTAssertNil(request.headers["content-type"])
    }

    func testClientDoesNotSetContentTypeWhenBodyIsNil() async throws {
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(method: "GET", path: "models", headers: ["content-type": "text/plain"], body: nil)

        let requests = await transport.recordedRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertNil(request.headers["Content-Type"])
        XCTAssertNil(request.headers["content-type"])
    }

    func testClientMissingAPIKeyThrowsBeforeSending() async throws {
        let response = OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data())
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(configuration: OpenAIConfiguration(apiKey: ""), transport: transport)

        do {
            _ = try await client.send(method: "GET", path: "models")
            XCTFail("Expected missing API key error")
        } catch let error as OpenAIClient.OpenAIClientError {
            XCTAssertEqual(error, .missingAPIKey)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let requests = await transport.recordedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testClientReturnsExactRaw2xxResponse() async throws {
        let rawBody = Data(#"{"opaque":true}"#.utf8)
        let response = OpenAIHTTPResponse(statusCode: 204, headers: ["x-response": "raw"], body: rawBody)
        let transport = RecordingTransport(response: response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let result = try await client.send(method: "POST", path: "responses", body: Data("{}".utf8))

        XCTAssertEqual(result, response)
    }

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
            XCTFail("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            XCTAssertEqual(error.statusCode, 400)
            XCTAssertEqual(error.response, response)
            XCTAssertEqual(error.body, body)
            XCTAssertEqual(error.requestID, "req_123")
            XCTAssertEqual(error.error, OpenAIError(
                message: "bad request",
                type: "invalid_request_error",
                param: "input",
                code: "bad_input"
            ))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testURLSessionTransportSendsMethodURLHeadersAndBody() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/responses"))
        let body = Data(#"{"input":"hello"}"#.utf8)
        let capturedRequest = LockedValue<URLRequest?>(nil)
        let transport = makeURLSessionTransport { request in
            capturedRequest.withLock { captured in
                captured = request
            }
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [:]
            ))
            return (response, Data())
        }
        let request = OpenAIHTTPRequest(
            method: "POST",
            url: url,
            headers: ["Authorization": "Bearer key", "Content-Type": "application/json"],
            body: body
        )

        _ = try await transport.send(request)

        let recorded = try XCTUnwrap(capturedRequest.withLock { $0 })
        XCTAssertEqual(recorded.httpMethod, "POST")
        XCTAssertEqual(recorded.url, url)
        XCTAssertEqual(recorded.value(forHTTPHeaderField: "Authorization"), "Bearer key")
        XCTAssertEqual(recorded.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(recorded.httpBodyStreamData(), body)
    }

    func testURLSessionTransportReturnsRaw429ResponseWithoutThrowing() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/responses"))
        let body = Data("rate-limited".utf8)
        let transport = makeURLSessionTransport { _ in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["X-Request-ID": "req_429"]
            ))
            return (response, body)
        }
        let request = OpenAIHTTPRequest(method: "POST", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        XCTAssertEqual(response.statusCode, 429)
        XCTAssertEqual(response.body, body)
        XCTAssertEqual(response.requestID, "req_429")
    }

    func testURLSessionTransportCapturesResponseHeadersAndBody() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/models"))
        let body = Data(#"{"ok":true}"#.utf8)
        let transport = makeURLSessionTransport { _ in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["X-Request-ID": "req_201", "Retry-After": "3"]
            ))
            return (response, body)
        }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        let response = try await transport.send(request)

        XCTAssertEqual(response.statusCode, 201)
        XCTAssertEqual(response.headers["X-Request-ID"], "req_201")
        XCTAssertEqual(response.headers["Retry-After"], "3")
        XCTAssertEqual(response.body, body)
    }

    func testURLSessionTransportPropagatesURLSessionError() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/models"))
        let transport = makeURLSessionTransport { _ in
            throw URLError(.notConnectedToInternet)
        }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        do {
            _ = try await transport.send(request)
            XCTFail("Expected URLSession error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testURLSessionTransportMapsNonHTTPResponseToInvalidResponse() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/models"))
        let transport = makeURLSessionTransport { _ in
            (URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil), Data())
        }
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        do {
            _ = try await transport.send(request)
            XCTFail("Expected invalid response")
        } catch let error as OpenAITransportError {
            XCTAssertEqual(error, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testURLSessionTransportStreamThrowsStreamingUnsupportedWhenIterated() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/v1/responses"))
        let transport = URLSessionOpenAITransport()
        let request = OpenAIHTTPRequest(method: "GET", url: url, headers: [:], body: nil)

        do {
            for try await _ in transport.stream(request) {}
            XCTFail("Expected streaming unsupported")
        } catch let error as OpenAITransportError {
            XCTAssertEqual(error, .streamingUnsupported)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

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
        let url = try XCTUnwrap(URL(string: baseURL))
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", baseURL: url),
            transport: transport
        )

        _ = try await client.send(method: "GET", path: path)

        let requests = await transport.recordedRequests()
        return try XCTUnwrap(requests.first)
    }

    private func makeURLSessionTransport(
        handler: @escaping TestURLProtocol.Handler
    ) -> URLSessionOpenAITransport {
        let id = TestURLProtocol.register(handler)
        addTeardownBlock {
            TestURLProtocol.unregister(id)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TestURLProtocol.self]
        configuration.httpAdditionalHeaders = [TestURLProtocol.handlerKey: id]
        let session = URLSession(configuration: configuration)
        addTeardownBlock {
            session.invalidateAndCancel()
        }

        return URLSessionOpenAITransport(session: session)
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
