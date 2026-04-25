import Foundation

public struct OpenAIBinaryResponse: Sendable, Equatable {
    public let data: Data
    public let contentType: String?
    public let contentLength: Int64?
    public let filename: String?
    public let requestID: String?
    public let headers: [String: String]

    public init(
        data: Data,
        contentType: String?,
        contentLength: Int64?,
        filename: String?,
        requestID: String?,
        headers: [String: String]
    ) {
        self.data = data
        self.contentType = contentType
        self.contentLength = contentLength
        self.filename = filename
        self.requestID = requestID
        self.headers = headers
    }
}

extension OpenAIClient {
    internal func sendBinary(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: Data? = nil,
        contentType: String? = nil,
        accept: String = "application/octet-stream"
    ) async throws -> OpenAIBinaryResponse {
        let response = try await send(
            method: method,
            path: path,
            headers: headers,
            body: body,
            contentType: contentType,
            accept: accept
        )

        return OpenAIBinaryResponse(
            data: response.body,
            contentType: openAIHeaderValue("content-type", in: response.headers),
            contentLength: openAIHeaderValue("content-length", in: response.headers).flatMap(Int64.init),
            filename: openAIFilename(from: openAIHeaderValue("content-disposition", in: response.headers)),
            requestID: response.requestID,
            headers: response.headers
        )
    }
}

internal func openAIHeaderValue(_ header: String, in headers: [String: String]) -> String? {
    for (name, value) in headers where openAIASCIILowercase(name) == header {
        return value
    }

    return nil
}

internal func openAIFilename(from contentDisposition: String?) -> String? {
    guard let contentDisposition else {
        return nil
    }

    guard let parameters = parseContentDispositionParameters(contentDisposition) else {
        return nil
    }

    var quotedFilename: String?

    for parameter in parameters {
        let name = openAIASCIILowercase(parameter.name.trimmingCharacters(in: .whitespacesAndNewlines))
        let value = parameter.value.trimmingCharacters(in: .whitespacesAndNewlines)

        if name == "filename*" {
            if let decoded = decodeRFC5987Filename(value) {
                return decoded
            }
        } else if name == "filename", quotedFilename == nil {
            quotedFilename = decodeDispositionValue(value)
        }
    }

    return quotedFilename
}

private func parseContentDispositionParameters(_ value: String) -> [(name: String, value: String)]? {
    var fields: [String] = []
    var current = ""
    var isQuoted = false
    var isEscaped = false

    for character in value {
        if isEscaped {
            current.append(character)
            isEscaped = false
            continue
        }

        if isQuoted, character == "\\" {
            current.append(character)
            isEscaped = true
            continue
        }

        if character == "\"" {
            current.append(character)
            isQuoted.toggle()
            continue
        }

        if character == ";", !isQuoted {
            fields.append(current)
            current = ""
            continue
        }

        current.append(character)
    }

    guard !isQuoted else {
        return nil
    }

    fields.append(current)

    return fields.dropFirst().compactMap { field in
        guard let equals = field.firstIndex(of: "=") else {
            return nil
        }

        let name = String(field[..<equals])
        let valueStart = field.index(after: equals)
        return (name: name, value: String(field[valueStart...]))
    }
}

private func decodeRFC5987Filename(_ value: String) -> String? {
    let unquoted = decodeDispositionValue(value) ?? value
    let pieces = unquoted.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)

    guard pieces.count == 3 else {
        return nil
    }

    let charset = openAIASCIILowercase(String(pieces[0]))
    guard charset == "utf-8" || charset == "us-ascii" else {
        return nil
    }

    return String(pieces[2]).removingPercentEncoding
}

private func decodeDispositionValue(_ value: String) -> String? {
    guard value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 else {
        return value.isEmpty ? nil : value
    }

    let inner = value.dropFirst().dropLast()
    var output = ""
    var isEscaped = false

    for character in inner {
        if isEscaped {
            output.append(character)
            isEscaped = false
        } else if character == "\\" {
            isEscaped = true
        } else {
            output.append(character)
        }
    }

    if isEscaped {
        output.append("\\")
    }

    return output
}

private func openAIASCIILowercase(_ string: String) -> String {
    String(
        string.utf8.map { byte in
            if byte >= 65 && byte <= 90 {
                return Character(UnicodeScalar(byte + 32))
            }

            return Character(UnicodeScalar(byte))
        })
}
