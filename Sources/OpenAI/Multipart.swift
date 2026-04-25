import Foundation

public struct OpenAIFileUpload: Sendable, Equatable {
    public let filename: String
    public let data: Data
    public let contentType: String

    public init(filename: String, data: Data, contentType: String = "application/octet-stream") {
        self.filename = filename
        self.data = data
        self.contentType = contentType
    }
}

public struct OpenAIMultipartFormData: Sendable, Equatable {
    public let boundary: String
    public let body: Data
    public let contentType: String

    public init(boundary: String, body: Data) throws {
        try OpenAIMultipartFormData.validateHeaderValue(boundary, field: "boundary")

        self.boundary = boundary
        self.body = body
        self.contentType = "multipart/form-data; boundary=\(boundary)"
    }

    fileprivate static func validateHeaderValue(_ value: String, field: String) throws {
        if value.utf8.contains(0x0D) || value.utf8.contains(0x0A) {
            throw OpenAIMultipartFormError.invalidHeaderValue(field: field)
        }
    }
}

public enum OpenAIMultipartFormError: Error, Sendable, Equatable {
    case invalidHeaderValue(field: String)
}

public struct OpenAIMultipartFormBuilder: Sendable {
    private let boundary: String
    private var parts: [Part] = []

    public init(boundary: String = "openai-swift-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    public mutating func append(_ value: String, name: String) {
        parts.append(Part(name: name, filename: nil, contentType: nil, body: Data(value.utf8)))
    }

    public mutating func append(_ data: Data, name: String, filename: String, contentType: String = "application/octet-stream") {
        parts.append(Part(name: name, filename: filename, contentType: contentType, body: data))
    }

    public mutating func append(_ file: OpenAIFileUpload, name: String) {
        append(file.data, name: name, filename: file.filename, contentType: file.contentType)
    }

    public mutating func appendJSON<Value: Encodable>(_ value: Value, name: String, encoder: JSONEncoder = JSONEncoder()) throws {
        let data = try encoder.encode(value)
        parts.append(Part(name: name, filename: nil, contentType: "application/json", body: data))
    }

    public func build() throws -> OpenAIMultipartFormData {
        try OpenAIMultipartFormData.validateHeaderValue(boundary, field: "boundary")

        var body = Data()

        for part in parts {
            try OpenAIMultipartFormData.validateHeaderValue(part.name, field: "name")
            if let filename = part.filename {
                try OpenAIMultipartFormData.validateHeaderValue(filename, field: "filename")
            }
            if let contentType = part.contentType {
                try OpenAIMultipartFormData.validateHeaderValue(contentType, field: "contentType")
            }

            body.appendUTF8("--\(boundary)\r\n")
            body.appendUTF8("Content-Disposition: form-data; name=\"\(escape(part.name))\"")
            if let filename = part.filename {
                body.appendUTF8("; filename=\"\(escape(filename))\"")
            }
            body.appendUTF8("\r\n")

            if let contentType = part.contentType {
                body.appendUTF8("Content-Type: \(contentType)\r\n")
            }

            body.appendUTF8("\r\n")
            body.append(part.body)
            body.appendUTF8("\r\n")
        }

        body.appendUTF8("--\(boundary)--\r\n")
        return try OpenAIMultipartFormData(boundary: boundary, body: body)
    }

    private func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private struct Part: Sendable, Equatable {
        let name: String
        let filename: String?
        let contentType: String?
        let body: Data
    }
}

private extension Data {
    mutating func appendUTF8(_ string: String) {
        append(contentsOf: string.utf8)
    }
}
