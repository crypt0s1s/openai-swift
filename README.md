# OpenAI Swift

A native Swift package for the OpenAI API.

This package is currently focused on the API surface needed by the companion
Swift Agents SDK, while remaining usable as a standalone OpenAI client. It is
experimental and not an official OpenAI SDK.

## Status and Disclaimer

This package was built quickly to explore a Swift-native implementation that
matches OpenAI SDK functionality closely enough for experimentation. It has not
been hardened for production use, and no functionality, compatibility, or API
stability is guaranteed. Use it at your own risk.

## Features

- Responses API, including streaming and stream accumulation
- Hosted tool request models for Responses
- Files, Uploads, Batches, and Vector Stores
- Chat Completions
- Embeddings
- Moderations
- Models
- Injectable transport for deterministic tests
- Swift Testing based test suite

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/crypt0s1s/openai-swift.git", branch: "main"),
]
```

Then add the `OpenAI` product to your target:

```swift
.target(
    name: "App",
    dependencies: [
        .product(name: "OpenAI", package: "openai-swift"),
    ]
)
```

## Basic Usage

```swift
import OpenAI

let client = OpenAIClient(apiKey: ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "")

let response = try await client.responses.create(
    OpenAIResponseCreateRequest(
        model: "gpt-4.1-mini",
        input: "Write a concise haiku about Swift."
    )
)

print(response.outputText ?? "")
```

## Streaming

```swift
let stream = client.responses.createStreaming(
    OpenAIResponseCreateRequest(
        model: "gpt-4.1-mini",
        input: "Count to five."
    )
)

for try await event in stream {
    print(event)
}
```

## Testing

The `OpenAITesting` product provides a fake transport for deterministic tests
without making network calls.

Run the test suite with:

```bash
swift test
```

## License

MIT. See [LICENSE](LICENSE).
