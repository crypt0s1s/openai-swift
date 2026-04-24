import OpenAI
import OpenAITesting
import XCTest

final class OpenAITestingTests: XCTestCase {
    func testFakeTransportRecordsSendRequestsInOrder() async throws {
        let transport = FakeOpenAITransport()
        let firstRequest = makeRequest(path: "/first")
        let secondRequest = makeRequest(path: "/second")
        transport.enqueueResponse(makeResponse(body: "first"))
        transport.enqueueResponse(makeResponse(body: "second"))

        _ = try await transport.send(firstRequest)
        _ = try await transport.send(secondRequest)

        XCTAssertEqual(transport.requests, [firstRequest, secondRequest])
    }

    func testClearRequestsClearsRecordedRequestsAndDoesNotAffectQueues() async throws {
        let transport = FakeOpenAITransport()
        let firstRequest = makeRequest(path: "/first")
        let secondRequest = makeRequest(path: "/second")
        let response = makeResponse(body: "queued")

        _ = try? await transport.send(firstRequest)
        transport.enqueueResponse(response)
        transport.clearRequests()
        let receivedResponse = try await transport.send(secondRequest)

        XCTAssertEqual(receivedResponse, response)
        XCTAssertEqual(transport.requests, [secondRequest])
    }

    func testQueuedSendResponsesAreFIFO() async throws {
        let transport = FakeOpenAITransport()
        let firstResponse = makeResponse(body: "first")
        let secondResponse = makeResponse(body: "second")
        transport.enqueueResponse(firstResponse)
        transport.enqueueResponse(secondResponse)

        let receivedFirstResponse = try await transport.send(makeRequest(path: "/first"))
        let receivedSecondResponse = try await transport.send(makeRequest(path: "/second"))

        XCTAssertEqual(receivedFirstResponse, firstResponse)
        XCTAssertEqual(receivedSecondResponse, secondResponse)
    }

    func testQueuedSendErrorsAreThrown() async {
        let transport = FakeOpenAITransport()
        transport.enqueueError(SampleError.sample)

        do {
            _ = try await transport.send(makeRequest())
            XCTFail("Expected send to throw")
        } catch let error as SampleError {
            XCTAssertEqual(error, .sample)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptySendQueueThrowsNoQueuedSendResultAndRecordsRequest() async {
        let transport = FakeOpenAITransport()
        let request = makeRequest()

        do {
            _ = try await transport.send(request)
            XCTFail("Expected send to throw")
        } catch let error as FakeOpenAITransportError {
            XCTAssertEqual(error, .noQueuedSendResult)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(transport.requests, [request])
    }

    func testQueuedStreamChunksAreEmittedFIFOAndFinish() async throws {
        let transport = FakeOpenAITransport()
        let chunks = [
            makeChunk("first"),
            makeChunk("second"),
            makeChunk("third"),
        ]
        transport.enqueueStream(chunks: chunks)

        let receivedChunks = try await collect(transport.stream(makeRequest()))

        XCTAssertEqual(receivedChunks, chunks)
    }

    func testQueuedStreamErrorsAreThrownByIteration() async {
        let transport = FakeOpenAITransport()
        transport.enqueueStreamError(SampleError.sample)

        do {
            _ = try await collect(transport.stream(makeRequest()))
            XCTFail("Expected stream iteration to throw")
        } catch let error as SampleError {
            XCTAssertEqual(error, .sample)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptyStreamQueueFailsWithNoQueuedStreamResultAndRecordsRequest() async {
        let transport = FakeOpenAITransport()
        let request = makeRequest()

        do {
            _ = try await collect(transport.stream(request))
            XCTFail("Expected stream iteration to throw")
        } catch let error as FakeOpenAITransportError {
            XCTAssertEqual(error, .noQueuedStreamResult)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(transport.requests, [request])
    }

    func testStreamRequestsRecordedImmediatelyWhenStreamIsCalledBeforeIteration() {
        let transport = FakeOpenAITransport()
        let request = makeRequest()
        transport.enqueueStream(chunks: [makeChunk("queued")])

        _ = transport.stream(request)

        XCTAssertEqual(transport.requests, [request])
    }

    func testFakeTransportSatisfiesSendableCompileHelper() {
        assertSendable(FakeOpenAITransport())
    }
}

private enum SampleError: Error, Sendable, Equatable {
    case sample
}

private func makeRequest(path: String = "/test") -> OpenAIHTTPRequest {
    OpenAIHTTPRequest(
        method: "POST",
        url: URL(string: "https://api.example.com\(path)")!,
        headers: ["x-test": path],
        body: Data(path.utf8)
    )
}

private func makeResponse(body: String) -> OpenAIHTTPResponse {
    OpenAIHTTPResponse(
        statusCode: 200,
        headers: ["x-response": body],
        body: Data(body.utf8)
    )
}

private func makeChunk(_ data: String) -> OpenAIStreamChunk {
    OpenAIStreamChunk(data: Data(data.utf8))
}

private func collect(_ stream: AsyncThrowingStream<OpenAIStreamChunk, Error>) async throws -> [OpenAIStreamChunk] {
    var chunks: [OpenAIStreamChunk] = []

    for try await chunk in stream {
        chunks.append(chunk)
    }

    return chunks
}

private func assertSendable<T: Sendable>(_ value: T) {
    _ = value
}
