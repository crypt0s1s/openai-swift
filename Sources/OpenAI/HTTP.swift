import Foundation

public struct OpenAIHTTPRequest: Sendable, Equatable {
    public let method: String
    public let url: URL
    public let headers: [String: String]
    public let body: Data?
    public let timeout: TimeInterval?

    public init(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?,
        timeout: TimeInterval? = nil
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }
}

public struct OpenAIHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public var requestID: String? {
        for (name, value) in headers where isRequestIDHeaderName(name) {
            return value
        }

        return nil
    }

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

private func isRequestIDHeaderName(_ name: String) -> Bool {
    let requestIDHeader = "x-request-id".utf8

    guard name.utf8.count == requestIDHeader.count else {
        return false
    }

    for (byte, expected) in zip(name.utf8, requestIDHeader) {
        var folded = byte
        if folded >= 65 && folded <= 90 {
            folded += 32
        }

        if folded != expected {
            return false
        }
    }

    return true
}

public struct OpenAIStreamChunk: Sendable, Equatable {
    public let event: String?
    public let data: Data

    public init(event: String? = nil, data: Data) {
        self.event = event
        self.data = data
    }
}

internal func percentEncodedOpenAIPathSegment(_ segment: String) -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/?#%")
    return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
}
