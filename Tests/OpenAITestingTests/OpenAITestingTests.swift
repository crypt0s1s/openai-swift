import OpenAI
import OpenAITesting
import Foundation
import Testing

struct OpenAITestingTests {

    @Test
    func testFakeTransportRecordsSendRequestsInOrder() async throws {
        let transport = FakeOpenAITransport()
        let firstRequest = makeRequest(path: "/first")
        let secondRequest = makeRequest(path: "/second")
        transport.enqueueResponse(makeResponse(body: "first"))
        transport.enqueueResponse(makeResponse(body: "second"))

        _ = try await transport.send(firstRequest)
        _ = try await transport.send(secondRequest)

        #expect(transport.requests == [firstRequest, secondRequest])
    }

    @Test
    func testClearRequestsClearsRecordedRequestsAndDoesNotAffectQueues() async throws {
        let transport = FakeOpenAITransport()
        let firstRequest = makeRequest(path: "/first")
        let secondRequest = makeRequest(path: "/second")
        let response = makeResponse(body: "queued")

        _ = try? await transport.send(firstRequest)
        transport.enqueueResponse(response)
        transport.clearRequests()
        let receivedResponse = try await transport.send(secondRequest)

        #expect(receivedResponse == response)
        #expect(transport.requests == [secondRequest])
    }

    @Test
    func testQueuedSendResponsesAreFIFO() async throws {
        let transport = FakeOpenAITransport()
        let firstResponse = makeResponse(body: "first")
        let secondResponse = makeResponse(body: "second")
        transport.enqueueResponse(firstResponse)
        transport.enqueueResponse(secondResponse)

        let receivedFirstResponse = try await transport.send(makeRequest(path: "/first"))
        let receivedSecondResponse = try await transport.send(makeRequest(path: "/second"))

        #expect(receivedFirstResponse == firstResponse)
        #expect(receivedSecondResponse == secondResponse)
    }

    @Test
    func testQueuedSendErrorsAreThrown() async {
        let transport = FakeOpenAITransport()
        transport.enqueueError(SampleError.sample)

        do {
            _ = try await transport.send(makeRequest())
            Issue.record("Expected send to throw")
        } catch let error as SampleError {
            #expect(error == .sample)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testEmptySendQueueThrowsNoQueuedSendResultAndRecordsRequest() async {
        let transport = FakeOpenAITransport()
        let request = makeRequest()

        do {
            _ = try await transport.send(request)
            Issue.record("Expected send to throw")
        } catch let error as FakeOpenAITransportError {
            #expect(error == .noQueuedSendResult)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(transport.requests == [request])
    }

    @Test
    func testQueuedStreamChunksAreEmittedFIFOAndFinish() async throws {
        let transport = FakeOpenAITransport()
        let chunks = [
            makeChunk("first"),
            makeChunk("second"),
            makeChunk("third"),
        ]
        transport.enqueueStream(chunks: chunks)

        let receivedChunks = try await collect(transport.stream(makeRequest()))

        #expect(receivedChunks == chunks)
    }

    @Test
    func testQueuedStreamErrorsAreThrownByIteration() async {
        let transport = FakeOpenAITransport()
        transport.enqueueStreamError(SampleError.sample)

        do {
            _ = try await collect(transport.stream(makeRequest()))
            Issue.record("Expected stream iteration to throw")
        } catch let error as SampleError {
            #expect(error == .sample)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func testEmptyStreamQueueFailsWithNoQueuedStreamResultAndRecordsRequest() async {
        let transport = FakeOpenAITransport()
        let request = makeRequest()

        do {
            _ = try await collect(transport.stream(request))
            Issue.record("Expected stream iteration to throw")
        } catch let error as FakeOpenAITransportError {
            #expect(error == .noQueuedStreamResult)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(transport.requests == [request])
    }

    @Test
    func testStreamRequestsRecordedImmediatelyWhenStreamIsCalledBeforeIteration() {
        let transport = FakeOpenAITransport()
        let request = makeRequest()
        transport.enqueueStream(chunks: [makeChunk("queued")])

        _ = transport.stream(request)

        #expect(transport.requests == [request])
    }

    @Test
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
