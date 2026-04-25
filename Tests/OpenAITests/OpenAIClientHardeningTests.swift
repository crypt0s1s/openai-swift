import Foundation
import Testing

@testable import OpenAI

struct OpenAIClientHardeningTests {
    private actor ScriptedTransportState {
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

            let outcome = outcomes.removeFirst()
            switch outcome {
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

    private struct ScriptedTransport: OpenAITransport {
        let state: ScriptedTransportState

        init(_ outcomes: [Outcome]) {
            self.state = ScriptedTransportState(outcomes)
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

    @Test
    func testDefaultTransportInitializersConstructWithoutExplicitTransport() {
        let apiKeyClient = OpenAIClient(apiKey: "key")
        let configurationClient = OpenAIClient(configuration: OpenAIConfiguration(apiKey: "key"))

        #expect(apiKeyClient.configuration.apiKey == "key")
        #expect(configurationClient.configuration.apiKey == "key")
    }

    @Test
    func testSDKHeadersAreAdded() async throws {
        let transport = ScriptedTransport([.response(okResponse())])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", requestTimeout: 12),
            transport: transport
        )

        _ = try await client.send(method: "POST", path: "responses", body: Data("{}".utf8))

        let request = try #require(await transport.recordedRequests().first)
        #expect(request.headers["User-Agent"] == "OpenAI/Swift 0.1.0")
        #expect(request.headers["X-Stainless-Lang"] == "swift")
        #expect(request.headers["X-Stainless-Package-Version"] == "0.1.0")
        #expect(request.headers["X-Stainless-OS"] != nil)
        #expect(request.headers["X-Stainless-Arch"] != nil)
        #expect(request.headers["X-Stainless-Runtime"] == "swift")
        #expect(request.headers["X-Stainless-Runtime-Version"] != nil)
        #expect(request.headers["X-Stainless-Retry-Count"] == "0")
        #expect(request.headers["X-Stainless-Timeout"] == "12")
    }

    @Test
    func testCallerSpoofedSDKHeadersAreReplaced() async throws {
        let transport = ScriptedTransport([.response(okResponse())])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(
            method: "GET",
            path: "models",
            headers: [
                "user-agent": "spoofed",
                "X-STAINLESS-LANG": "spoofed",
                "x-stainless-package-version": "spoofed",
                "x-stainless-os": "spoofed",
                "x-stainless-arch": "spoofed",
                "x-stainless-runtime": "spoofed",
                "x-stainless-runtime-version": "spoofed",
                "x-stainless-retry-count": "99",
                "x-stainless-timeout": "99",
            ]
        )

        let request = try #require(await transport.recordedRequests().first)
        #expect(request.headers["User-Agent"] == "OpenAI/Swift 0.1.0")
        #expect(request.headers["X-Stainless-Lang"] == "swift")
        #expect(request.headers["X-Stainless-Package-Version"] == "0.1.0")
        #expect(request.headers["X-Stainless-OS"] != nil)
        #expect(request.headers["X-Stainless-Arch"] != nil)
        #expect(request.headers["X-Stainless-Runtime"] == "swift")
        #expect(request.headers["X-Stainless-Runtime-Version"] != nil)
        #expect(request.headers["X-Stainless-Retry-Count"] == "0")
        #expect(request.headers["X-Stainless-Timeout"] == nil)
        #expect(request.headers["user-agent"] == nil)
        #expect(request.headers["X-STAINLESS-LANG"] == nil)
        #expect(request.headers["x-stainless-package-version"] == nil)
        #expect(request.headers["x-stainless-os"] == nil)
        #expect(request.headers["x-stainless-arch"] == nil)
        #expect(request.headers["x-stainless-runtime"] == nil)
        #expect(request.headers["x-stainless-runtime-version"] == nil)
        #expect(request.headers["x-stainless-retry-count"] == nil)
        #expect(request.headers["x-stainless-timeout"] == nil)
    }

    @Test
    func testRequestTimeoutZeroDisablesTimeoutAndHeader() async throws {
        let transport = ScriptedTransport([.response(okResponse())])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", requestTimeout: 0),
            transport: transport
        )

        let response = try await client.send(method: "GET", path: "models")

        let request = try #require(await transport.recordedRequests().first)
        #expect(response.statusCode == 200)
        #expect(request.headers["X-Stainless-Timeout"] == nil)
        #expect(request.timeout == nil)
    }

    @Test
    func testRequestTimeoutIsCarriedOnHTTPRequest() async throws {
        let transport = ScriptedTransport([.response(okResponse())])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", requestTimeout: 0.25),
            transport: transport
        )

        let response = try await client.send(method: "GET", path: "models")

        let request = try #require(await transport.recordedRequests().first)
        #expect(response.statusCode == 200)
        #expect(request.headers["X-Stainless-Timeout"] == "0")
        #expect(request.timeout == 0.25)
    }

    @Test(arguments: [408, 409, 429, 500])
    func testRetryableStatusRetries(statusCode: Int) async throws {
        let transport = ScriptedTransport([
            .response(
                OpenAIHTTPResponse(statusCode: statusCode, headers: ["Retry-After-Ms": "0"], body: Data())),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.send(method: "GET", path: "models")

        #expect(response.statusCode == 200)
        #expect(await transport.recordedRequests().count == 2)
    }

    @Test
    func testShouldRetryFalsePreventsRetry() async throws {
        let response = OpenAIHTTPResponse(
            statusCode: 500,
            headers: ["X-Should-Retry": "false"],
            body: Data("server-error".utf8)
        )
        let transport = ScriptedTransport([.response(response), .response(okResponse())])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.send(method: "GET", path: "models")
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 500)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(await transport.recordedRequests().count == 1)
    }

    @Test
    func testShouldRetryTrueRetriesNormallyNonRetryableStatus() async throws {
        let transport = ScriptedTransport([
            .response(
                OpenAIHTTPResponse(
                    statusCode: 400, headers: ["x-should-retry": "true", "retry-after-ms": "0"], body: Data())
            ),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.send(method: "GET", path: "models")

        #expect(response.statusCode == 200)
        #expect(await transport.recordedRequests().count == 2)
    }

    @Test
    func testRetryAfterZeroAndPastHTTPDateDoNotBlockRetries() async throws {
        let transport = ScriptedTransport([
            .response(
                OpenAIHTTPResponse(statusCode: 429, headers: ["Retry-After-Ms": "0"], body: Data())),
            .response(
                OpenAIHTTPResponse(
                    statusCode: 500, headers: ["Retry-After": "Wed, 21 Oct 2015 07:28:00 GMT"], body: Data())),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.send(method: "GET", path: "models")

        #expect(response.statusCode == 200)
        #expect(await transport.recordedRequests().count == 3)
    }

    @Test
    func testRetryCountHeadersUseAttemptIndex() async throws {
        let transport = ScriptedTransport([
            .response(
                OpenAIHTTPResponse(statusCode: 429, headers: ["Retry-After-Ms": "0"], body: Data())),
            .response(
                OpenAIHTTPResponse(statusCode: 500, headers: ["Retry-After-Ms": "0"], body: Data())),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.send(method: "GET", path: "models")

        let requests = await transport.recordedRequests()
        #expect(requests.map { $0.headers["X-Stainless-Retry-Count"] } == ["0", "1", "2"])
    }

    @Test
    func testMaxRetriesZeroMeansOneAttempt() async throws {
        let transport = ScriptedTransport([
            .response(
                OpenAIHTTPResponse(statusCode: 429, headers: ["Retry-After-Ms": "0"], body: Data())),
            .response(okResponse()),
        ])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", maxRetries: 0),
            transport: transport
        )

        do {
            _ = try await client.send(method: "GET", path: "models")
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 429)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(await transport.recordedRequests().count == 1)
    }

    @Test
    func testTransportErrorRetriesAndCanRecover() async throws {
        let transport = ScriptedTransport([
            .error(URLError(.notConnectedToInternet)),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.send(method: "GET", path: "models")

        #expect(response.statusCode == 200)
        #expect(await transport.recordedRequests().count == 2)
    }

    @Test
    func testNormal400DoesNotRetryAndThrowsStatusError() async throws {
        let transport = ScriptedTransport([
            .response(OpenAIHTTPResponse(statusCode: 400, headers: [:], body: Data("bad".utf8))),
            .response(okResponse()),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.send(method: "GET", path: "models")
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 400)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(await transport.recordedRequests().count == 1)
    }

    private func okResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data("ok".utf8))
    }
}
