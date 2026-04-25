import Foundation

public extension OpenAIClient {
    var files: OpenAIFilesEndpoint {
        OpenAIFilesEndpoint(client: self)
    }
}

public struct OpenAIFilesEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func upload(_ request: OpenAIFileCreateRequest) async throws -> OpenAIFileObject {
        var builder = OpenAIMultipartFormBuilder()
        builder.append(request.file, name: "file")
        builder.append(request.purpose.rawValue, name: "purpose")

        if let expiresAfter = request.expiresAfter {
            builder.append(expiresAfter.anchor, name: "expires_after[anchor]")
            builder.append(String(expiresAfter.seconds), name: "expires_after[seconds]")
        }

        let form = try builder.build()
        let response = try await client.send(
            method: "POST",
            path: "files",
            body: form.body,
            contentType: form.contentType
        )
        return try JSONDecoder().decode(OpenAIFileObject.self, from: response.body)
    }

    public func new(_ request: OpenAIFileCreateRequest) async throws -> OpenAIFileObject {
        try await upload(request)
    }

    public func get(_ fileID: String) async throws -> OpenAIFileObject {
        guard !fileID.isEmpty else {
            throw OpenAIFileError.missingFileID
        }

        let response = try await client.send(method: "GET", path: filePath(fileID))
        return try JSONDecoder().decode(OpenAIFileObject.self, from: response.body)
    }

    public func list(_ query: OpenAIFileListRequest = .init()) async throws -> OpenAICursorPage<OpenAIFileObject> {
        let response = try await client.send(method: "GET", path: openAIPath("files", queryItems: query.queryItems))
        return try JSONDecoder().decode(OpenAICursorPage<OpenAIFileObject>.self, from: response.body)
    }

    public func listAutoPaging(_ query: OpenAIFileListRequest = .init()) -> OpenAICursorPageSequence<OpenAIFileObject> {
        OpenAICursorPageSequence(initialCursor: query.after) { after in
            var nextQuery = query
            nextQuery.after = after
            return try await list(nextQuery)
        }
    }

    public func delete(_ fileID: String) async throws -> OpenAIFileDeleted {
        guard !fileID.isEmpty else {
            throw OpenAIFileError.missingFileID
        }

        let response = try await client.send(method: "DELETE", path: filePath(fileID))
        return try JSONDecoder().decode(OpenAIFileDeleted.self, from: response.body)
    }

    public func content(_ fileID: String) async throws -> OpenAIBinaryResponse {
        guard !fileID.isEmpty else {
            throw OpenAIFileError.missingFileID
        }

        return try await client.sendBinary(method: "GET", path: "\(filePath(fileID))/content", accept: "application/binary")
    }

    private func filePath(_ fileID: String) -> String {
        "files/\(percentEncodedOpenAIPathSegment(fileID))"
    }
}

public enum OpenAIFileError: Error, Sendable, Equatable {
    case missingFileID
}

public struct OpenAIFileObject: Decodable, Sendable, Equatable, OpenAIIdentifiablePageItem {
    public let id: String
    public let bytes: Int64
    public let createdAt: Int64
    public let filename: String
    public let object: String?
    public let purpose: OpenAIFileObjectPurpose
    public let status: OpenAIFileObjectStatus?
    public let expiresAt: Int64?
    public let statusDetails: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case bytes
        case createdAt = "created_at"
        case filename
        case object
        case purpose
        case status
        case expiresAt = "expires_at"
        case statusDetails = "status_details"
    }
}

public struct OpenAIFileDeleted: Decodable, Sendable, Equatable {
    public let id: String
    public let deleted: Bool
    public let object: String?
}

public struct OpenAIFileCreateRequest: Sendable, Equatable {
    public let file: OpenAIFileUpload
    public let purpose: OpenAIFilePurpose
    public let expiresAfter: OpenAIFileExpiresAfter?

    public init(
        file: OpenAIFileUpload,
        purpose: OpenAIFilePurpose,
        expiresAfter: OpenAIFileExpiresAfter? = nil
    ) {
        self.file = file
        self.purpose = purpose
        self.expiresAfter = expiresAfter
    }
}

public struct OpenAIFileExpiresAfter: Sendable, Equatable {
    public let seconds: Int64
    public let anchor: String

    public init(seconds: Int64, anchor: String = "created_at") {
        self.seconds = seconds
        self.anchor = anchor
    }
}

public struct OpenAIFileListRequest: Sendable, Equatable {
    public var after: String?
    public var limit: Int64?
    public var order: OpenAIListOrder?
    public var purpose: OpenAIFilePurpose?

    public init(
        after: String? = nil,
        limit: Int64? = nil,
        order: OpenAIListOrder? = nil,
        purpose: OpenAIFilePurpose? = nil
    ) {
        self.after = after
        self.limit = limit
        self.order = order
        self.purpose = purpose
    }

    internal var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []

        if let after {
            items.append(URLQueryItem(name: "after", value: after))
        }

        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }

        if let order {
            items.append(URLQueryItem(name: "order", value: order.rawValue))
        }

        if let purpose {
            items.append(URLQueryItem(name: "purpose", value: purpose.rawValue))
        }

        return items
    }
}

public struct OpenAIFilePurpose: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let assistants = Self(rawValue: "assistants")
    public static let batch = Self(rawValue: "batch")
    public static let fineTune = Self(rawValue: "fine-tune")
    public static let vision = Self(rawValue: "vision")
    public static let userData = Self(rawValue: "user_data")
    public static let evals = Self(rawValue: "evals")
}

public struct OpenAIFileObjectPurpose: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let assistants = Self(rawValue: "assistants")
    public static let assistantsOutput = Self(rawValue: "assistants_output")
    public static let batch = Self(rawValue: "batch")
    public static let batchOutput = Self(rawValue: "batch_output")
    public static let fineTune = Self(rawValue: "fine-tune")
    public static let fineTuneResults = Self(rawValue: "fine-tune-results")
    public static let vision = Self(rawValue: "vision")
    public static let userData = Self(rawValue: "user_data")
}

public struct OpenAIFileObjectStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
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

    public static let uploaded = Self(rawValue: "uploaded")
    public static let processed = Self(rawValue: "processed")
    public static let error = Self(rawValue: "error")
}
