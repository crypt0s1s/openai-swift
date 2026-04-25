// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "openai-swift",
    platforms: [
        .macOS(.v10_15),
        .iOS(.v13),
        .tvOS(.v13),
        .watchOS(.v6),
    ],
    products: [
        .library(
            name: "OpenAI",
            targets: ["OpenAI"]
        ),
        .library(
            name: "OpenAITesting",
            targets: ["OpenAITesting"]
        ),
    ],
    targets: [
        .target(
            name: "OpenAI"
        ),
        .target(
            name: "OpenAITesting",
            dependencies: ["OpenAI"]
        ),
        .testTarget(
            name: "OpenAITests",
            dependencies: ["OpenAI", "OpenAITesting"]
        ),
        .testTarget(
            name: "OpenAITestingTests",
            dependencies: ["OpenAITesting", "OpenAI"]
        ),
    ]
)
