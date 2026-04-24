public protocol OpenAITransport: Sendable {
    func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse
    func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error>
}
