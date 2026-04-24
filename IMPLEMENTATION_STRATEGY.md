# OpenAI Swift Partial SDK Implementation Strategy

## Purpose

`openai-swift` should start as a partial native Swift OpenAI API SDK that supports the Swift Agents SDK. It should be designed so it can grow into a fuller OpenAI SDK later, but v1 should stay focused on the endpoints and wire types required by `openai-agents-swift`.

This package should not contain agent orchestration logic. Agents, tools, handoffs, guardrails, and sessions belong in `openai-agents-swift`. This package owns OpenAI API transport, request/response models, streaming, auth, errors, and endpoint clients.

## Initial Scope

Implement the minimum OpenAI API surface needed by Agents v1:

- Responses create
- Responses streaming
- Responses request, response, output item, tool call, and stream event models
- structured output request models
- function tool request models
- hosted tool request models used by Agents v1
- usage models
- request id extraction
- API key, base URL, organization/project headers if needed
- retry/error normalization hooks
- Conversations APIs only if Agents v1 supports OpenAI-managed sessions

Defer all unrelated API areas:

- images as standalone APIs
- audio/speech APIs
- files/vector stores outside hosted tool payloads
- evals
- batches
- fine-tuning
- webhooks
- model catalog management
- admin endpoints

## Package Shape

Use Swift Package Manager:

- `OpenAI`: public client, endpoint namespaces, wire models, errors, transport
- `OpenAITesting`: fake transport, fixture helpers, streaming test utilities

Recommended public shape:

```swift
let client = OpenAIClient(apiKey: "...") 

let response = try await client.responses.create(
    ResponsesCreateRequest(
        model: "gpt-5.5",
        input: .text("Hello")
    )
)

for try await event in client.responses.stream(request) {
    // handle ResponsesStreamEvent
}
```

Keep the API stable enough for `OpenAIAgentsOpenAI`, but do not over-design the public surface before the Agents provider is using it.

## Transport Boundary

Create an injectable transport from the start:

```swift
public protocol OpenAITransport: Sendable {
    func send(_ request: OpenAIHTTPRequest) async throws -> OpenAIHTTPResponse
    func stream(_ request: OpenAIHTTPRequest) -> AsyncThrowingStream<OpenAIStreamChunk, Error>
}
```

Default implementation can use `URLSession`. Tests should use `OpenAITesting` fake transports.

The transport boundary is what lets this package remain useful later if request middleware, custom auth, proxies, Azure-compatible endpoints, or alternate networking stacks are needed.

## Source References

Use these local repos as references:

- `openai-go`: primary reference for endpoint organization, request options, low-level wire models, streaming, and error handling.
- `openai-agents-js/packages/agents-openai`: reference for the subset Agents actually consumes.
- `openai-agents-python/src/agents/models/openai_responses.py`: mature behavior reference for Responses conversion and streaming edge cases.

Do not copy Go or TypeScript APIs mechanically. Swift should use `Codable`, `Sendable`, `AsyncSequence`, value types, and explicit error enums where practical.

## Implementation Phases

### Phase 1: Foundation

- `Package.swift`
- `OpenAIClient`
- `OpenAITransport`
- default `URLSession` transport
- fake test transport
- auth and base URL configuration
- basic error type

### Phase 2: Responses Non-Streaming

- `ResponsesCreateRequest`
- `ResponsesResponse`
- output item model types
- usage model
- request encoding tests
- response decoding tests
- `client.responses.create(...)`

### Phase 3: Responses Streaming

- stream request support
- SSE/chunk parsing
- `ResponsesStreamEvent`
- cancellation behavior
- fixture tests for event decoding

### Phase 4: Tool and Structured Output Models

- function tool request models
- hosted tool request models needed by Agents v1
- structured output request models
- strict JSON schema pass-through
- compatibility tests against Agents provider payloads

### Phase 5: Conversations if Needed

- conversation create
- conversation item create/list if needed by Agents sessions
- tests based on `openai-go/conversations`

## Non-Goals for V1

- Complete OpenAI API SDK parity
- Agent orchestration
- Macros
- UI helpers
- Full Azure compatibility
- Broad endpoint generation

## Dependency Direction

```text
openai-swift / OpenAI
  low-level OpenAI API client

openai-agents-swift / OpenAIAgentsOpenAI
  depends on OpenAI
  adapts Agents model requests to OpenAI requests

openai-agents-swift / OpenAIAgentsCore
  no OpenAI dependency
```

This keeps the OpenAI client reusable without making full SDK parity a blocker for the Agents project.
