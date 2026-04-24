import Foundation
import OpenAI

public enum FakeOpenAITransportError: Error, Sendable, Equatable {
    case noQueuedSendResult
    case noQueuedStreamResult
}

public final class FakeOpenAITransport: OpenAITransport, @unchecked Sendable {
    private enum SendResult: Sendable {
        case response(OpenAIHTTPResponse)
        case failure(any Error & Sendable)
    }

    private enum StreamResult: Sendable {
        case chunks([OpenAIStreamChunk])
        case failure(any Error & Sendable)
    }

    private let lock = NSLock()
    private var recordedRequests: [OpenAIHTTPRequest] = []
    private var sendResults: [SendResult] = []
    private var streamResults: [StreamResult] = []

    public init() {}

    public var requests: [OpenAIHTTPRequest] {
        lock.withLock {
            recordedRequests
        }
    }

    public func clearRequests() {
        lock.withLock {
            recordedRequests.removeAll()
        }
    }

    public func enqueueResponse(_ response: OpenAIHTTPResponse) {
        lock.withLock {
            sendResults.append(.response(response))
        }
    }

    public func enqueueError(_ error: any Error & Sendable) {
        lock.withLock {
            sendResults.append(.failure(error))
        }
    }

    public func enqueueStream(chunks: [OpenAIStreamChunk]) {
        lock.withLock {
            streamResults.append(.chunks(chunks))
        }
    }

    public func enqueueStreamError(_ error: any Error & Sendable) {
        lock.withLock {
            streamResults.append(.failure(error))
        }
    }

    public func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse {
        let result = lock.withLock {
            recordedRequests.append(request)

            guard !sendResults.isEmpty else {
                return SendResult.failure(FakeOpenAITransportError.noQueuedSendResult)
            }

            return sendResults.removeFirst()
        }

        switch result {
        case let .response(response):
            return response
        case let .failure(error):
            throw error
        }
    }

    public func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error> {
        let result = lock.withLock {
            recordedRequests.append(request)

            guard !streamResults.isEmpty else {
                return StreamResult.failure(FakeOpenAITransportError.noQueuedStreamResult)
            }

            return streamResults.removeFirst()
        }

        return AsyncThrowingStream { continuation in
            switch result {
            case let .chunks(chunks):
                for chunk in chunks {
                    continuation.yield(chunk)
                }
                continuation.finish()
            case let .failure(error):
                continuation.finish(throwing: error)
            }
        }
    }
}
