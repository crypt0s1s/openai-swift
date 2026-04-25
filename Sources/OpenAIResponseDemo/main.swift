import Foundation
import OpenAI

@main
struct OpenAIResponseDemo {
    static func main() async {
        do {
            let options = try DemoOptions.parse(CommandLine.arguments.dropFirst())
            let response = try await runDemo(options: options)
            printResponse(response)
        } catch let error as DemoError {
            writeError(error.description)
            exit(error.exitCode)
        } catch let error as OpenAIAPIStatusError {
            writeError("OpenAI API request failed with status \(error.statusCode).")

            if let requestID = error.requestID {
                writeError("Request ID: \(requestID)")
            }

            if let apiError = error.error {
                writeError("API error: \(apiError.message)")
            } else if let body = String(data: error.body, encoding: .utf8), !body.isEmpty {
                writeError("Response body: \(body)")
            }

            exit(1)
        } catch {
            writeError("Demo failed: \(error)")
            exit(1)
        }
    }

    private static func runDemo(options: DemoOptions) async throws -> OpenAIResponse {
        guard let apiKey = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !apiKey.isEmpty else {
            throw DemoError.missingAPIKey
        }

        let client = OpenAIClient(
            apiKey: apiKey,
            transport: URLSessionOpenAITransport()
        )

        return try await client.responses.create(.init(
            model: options.model,
            input: [
                OpenAIResponseInputMessage(
                    role: "user",
                    content: options.prompt
                ),
            ]
        ))
    }

    private static func printResponse(_ response: OpenAIResponse) {
        print("Response ID: \(response.id)")

        if let status = response.status {
            print("Status: \(status)")
        }

        if let model = response.model {
            print("Model: \(model)")
        }

        if let outputText = response.outputText, !outputText.isEmpty {
            print("")
            print(outputText)
        } else {
            print("")
            print("(No output text returned.)")
        }

        if let usage = response.usage {
            print("")
            print("Usage:")
            print("  input_tokens: \(usage.inputTokens.map(String.init) ?? "n/a")")
            print("  output_tokens: \(usage.outputTokens.map(String.init) ?? "n/a")")
            print("  total_tokens: \(usage.totalTokens.map(String.init) ?? "n/a")")
        }
    }

    private static func writeError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}

private struct DemoOptions {
    let model: String
    let prompt: String

    static func parse(_ arguments: ArraySlice<String>) throws -> DemoOptions {
        var model = ProcessInfo.processInfo.environment["OPENAI_SWIFT_DEMO_MODEL"] ?? "gpt-4.1-mini"
        var promptParts: [String] = []
        var index = arguments.startIndex

        while index < arguments.endIndex {
            let argument = arguments[index]

            switch argument {
            case "--help", "-h":
                throw DemoError.helpRequested
            case "--model":
                let valueIndex = arguments.index(after: index)
                guard valueIndex < arguments.endIndex else {
                    throw DemoError.missingModelValue
                }

                model = arguments[valueIndex]
                index = arguments.index(after: valueIndex)
            default:
                promptParts.append(argument)
                index = arguments.index(after: index)
            }
        }

        let prompt = promptParts.isEmpty
            ? "Reply with exactly: pong"
            : promptParts.joined(separator: " ")

        return DemoOptions(model: model, prompt: prompt)
    }
}

private enum DemoError: Error, CustomStringConvertible {
    case helpRequested
    case missingAPIKey
    case missingModelValue

    var description: String {
        switch self {
        case .helpRequested:
            return """
            Usage:
              OPENAI_API_KEY=sk-... swift run OpenAIResponseDemo [--model MODEL] [PROMPT]

            Examples:
              OPENAI_API_KEY=sk-... swift run OpenAIResponseDemo
              OPENAI_API_KEY=sk-... swift run OpenAIResponseDemo --model gpt-4.1-mini "Say hello in one sentence"

            Environment:
              OPENAI_API_KEY              Required API key.
              OPENAI_SWIFT_DEMO_MODEL    Optional default model when --model is omitted.
            """
        case .missingAPIKey:
            return "Missing OPENAI_API_KEY. Run: export OPENAI_API_KEY=\"sk-...\""
        case .missingModelValue:
            return "Missing value after --model."
        }
    }

    var exitCode: Int32 {
        switch self {
        case .helpRequested:
            return 0
        case .missingAPIKey, .missingModelValue:
            return 1
        }
    }
}
