import Foundation

public enum OpenAITransportError: Error, Sendable, Equatable {
    case invalidResponse
    case requestTimedOut
    case streamingUnsupported
}

public enum OpenAIResponseError: Error, Sendable, Equatable {
    case missingResponseID
}

public enum OpenAIModelError: Error, Sendable, Equatable {
    case missingModelID
}

public struct OpenAIError: Error, Decodable, Sendable, Equatable {
    public let message: String
    public let type: String?
    public let param: String?
    public let code: String?

    public init(message: String, type: String?, param: String?, code: String?) {
        self.message = message
        self.type = type
        self.param = param
        self.code = code
    }
}

public struct OpenAIAPIStatusError: Error, Sendable, Equatable {
    public let statusCode: Int
    public let response: OpenAIHTTPResponse
    public let error: OpenAIError?
    public let requestID: String?
    public let body: Data

    public init(statusCode: Int, response: OpenAIHTTPResponse, error: OpenAIError?, requestID: String?, body: Data) {
        self.statusCode = statusCode
        self.response = response
        self.error = error
        self.requestID = requestID
        self.body = body
    }

    public static func make(from response: OpenAIHTTPResponse) -> OpenAIAPIStatusError {
        let payload = try? JSONDecoder().decode(OpenAIErrorPayload.self, from: response.body)

        return OpenAIAPIStatusError(
            statusCode: response.statusCode,
            response: response,
            error: payload?.error?.openAIError,
            requestID: response.requestID,
            body: response.body
        )
    }
}

private struct OpenAIErrorPayload: Decodable {
    let error: OpenAIErrorBody?
}

private struct OpenAIErrorBody: Decodable {
    let message: String?
    let type: String?
    let param: String?
    let code: String?

    var openAIError: OpenAIError? {
        guard let message else {
            return nil
        }

        return OpenAIError(message: message, type: type, param: param, code: code)
    }
}
