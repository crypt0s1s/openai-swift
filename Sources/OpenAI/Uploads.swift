import Foundation

public extension OpenAIClient {
    var uploads: OpenAIUploadsEndpoint {
        OpenAIUploadsEndpoint(client: self)
    }
}

public struct OpenAIUploadsEndpoint: Sendable {
    private let client: OpenAIClient

    public var parts: OpenAIUploadPartsEndpoint {
        OpenAIUploadPartsEndpoint(client: client)
    }

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIUploadCreateRequest) async throws -> OpenAIUpload {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "uploads", body: body)
        return try JSONDecoder().decode(OpenAIUpload.self, from: response.body)
    }

    public func new(_ request: OpenAIUploadCreateRequest) async throws -> OpenAIUpload {
        try await create(request)
    }

    public func complete(_ uploadID: String, _ request: OpenAIUploadCompleteRequest) async throws -> OpenAIUpload {
        guard !uploadID.isEmpty else {
            throw OpenAIUploadError.missingUploadID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "\(uploadPath(uploadID))/complete", body: body)
        return try JSONDecoder().decode(OpenAIUpload.self, from: response.body)
    }

    public func cancel(_ uploadID: String) async throws -> OpenAIUpload {
        guard !uploadID.isEmpty else {
            throw OpenAIUploadError.missingUploadID
        }

        let response = try await client.send(method: "POST", path: "\(uploadPath(uploadID))/cancel")
        return try JSONDecoder().decode(OpenAIUpload.self, from: response.body)
    }

    private func uploadPath(_ uploadID: String) -> String {
        "uploads/\(percentEncodedOpenAIPathSegment(uploadID))"
    }
}

public struct OpenAIUploadPartsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ uploadID: String, _ request: OpenAIUploadPartCreateRequest) async throws -> OpenAIUploadPart {
        guard !uploadID.isEmpty else {
            throw OpenAIUploadError.missingUploadID
        }

        var builder = OpenAIMultipartFormBuilder()
        builder.append(request.data, name: "data", filename: request.filename, contentType: request.contentType)
        let form = try builder.build()
        let response = try await client.send(
            method: "POST",
            path: "\(uploadPath(uploadID))/parts",
            body: form.body,
            contentType: form.contentType
        )
        return try JSONDecoder().decode(OpenAIUploadPart.self, from: response.body)
    }

    public func new(_ uploadID: String, _ request: OpenAIUploadPartCreateRequest) async throws -> OpenAIUploadPart {
        try await create(uploadID, request)
    }

    private func uploadPath(_ uploadID: String) -> String {
        "uploads/\(percentEncodedOpenAIPathSegment(uploadID))"
    }
}

public enum OpenAIUploadError: Error, Sendable, Equatable {
    case missingUploadID
}

public struct OpenAIUpload: Decodable, Sendable, Equatable {
    public let id: String
    public let bytes: Int64
    public let createdAt: Int64
    public let expiresAt: Int64
    public let filename: String
    public let object: String?
    public let purpose: OpenAIFilePurpose
    public let status: OpenAIUploadStatus
    public let file: OpenAIFileObject?

    private enum CodingKeys: String, CodingKey {
        case id
        case bytes
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case filename
        case object
        case purpose
        case status
        case file
    }
}

public struct OpenAIUploadPart: Decodable, Sendable, Equatable {
    public let id: String
    public let createdAt: Int64
    public let object: String?
    public let uploadID: String

    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case object
        case uploadID = "upload_id"
    }
}

public struct OpenAIUploadCreateRequest: Encodable, Sendable, Equatable {
    public let bytes: Int64
    public let filename: String
    public let mimeType: String
    public let purpose: OpenAIFilePurpose
    public let expiresAfter: OpenAIUploadExpiresAfter?

    public init(
        bytes: Int64,
        filename: String,
        mimeType: String,
        purpose: OpenAIFilePurpose,
        expiresAfter: OpenAIUploadExpiresAfter? = nil
    ) {
        self.bytes = bytes
        self.filename = filename
        self.mimeType = mimeType
        self.purpose = purpose
        self.expiresAfter = expiresAfter
    }

    private enum CodingKeys: String, CodingKey {
        case bytes
        case filename
        case mimeType = "mime_type"
        case purpose
        case expiresAfter = "expires_after"
    }
}

public struct OpenAIUploadExpiresAfter: Codable, Sendable, Equatable, Hashable {
    public let seconds: Int64
    public let anchor: OpenAIUploadExpiresAfterAnchor

    public init(seconds: Int64, anchor: OpenAIUploadExpiresAfterAnchor = .createdAt) {
        self.seconds = seconds
        self.anchor = anchor
    }
}

public struct OpenAIUploadExpiresAfterAnchor: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let createdAt = Self(rawValue: "created_at")
}

public struct OpenAIUploadCompleteRequest: Encodable, Sendable, Equatable {
    public let partIDs: [String]
    public let md5: String?

    public init(partIDs: [String], md5: String? = nil) {
        self.partIDs = partIDs
        self.md5 = md5
    }

    private enum CodingKeys: String, CodingKey {
        case partIDs = "part_ids"
        case md5
    }
}

public struct OpenAIUploadPartCreateRequest: Sendable, Equatable {
    public let data: Data
    public let filename: String
    public let contentType: String

    public init(
        data: Data,
        filename: String = "anonymous_file",
        contentType: String = "application/octet-stream"
    ) {
        self.data = data
        self.filename = filename
        self.contentType = contentType
    }
}

public struct OpenAIUploadStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let pending = Self(rawValue: "pending")
    public static let completed = Self(rawValue: "completed")
    public static let cancelled = Self(rawValue: "cancelled")
    public static let expired = Self(rawValue: "expired")
}
