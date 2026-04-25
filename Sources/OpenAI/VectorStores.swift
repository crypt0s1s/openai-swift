import Foundation

public extension OpenAIClient {
    var vectorStores: OpenAIVectorStoresEndpoint {
        OpenAIVectorStoresEndpoint(client: self)
    }
}

public struct OpenAIVectorStoresEndpoint: Sendable {
    public var files: OpenAIVectorStoreFilesEndpoint {
        OpenAIVectorStoreFilesEndpoint(client: client)
    }

    public var fileBatches: OpenAIVectorStoreFileBatchesEndpoint {
        OpenAIVectorStoreFileBatchesEndpoint(client: client)
    }

    private let client: OpenAIClient
    private let betaHeaders = ["OpenAI-Beta": "assistants=v2"]

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ request: OpenAIVectorStoreCreateRequest) async throws -> OpenAIVectorStore {
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: "vector_stores", headers: betaHeaders, body: body)
        return try JSONDecoder().decode(OpenAIVectorStore.self, from: response.body)
    }

    public func new(_ request: OpenAIVectorStoreCreateRequest) async throws -> OpenAIVectorStore {
        try await create(request)
    }

    public func get(_ vectorStoreID: String) async throws -> OpenAIVectorStore {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let response = try await client.send(method: "GET", path: vectorStorePath(vectorStoreID), headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStore.self, from: response.body)
    }

    public func update(_ vectorStoreID: String, _ request: OpenAIVectorStoreUpdateRequest) async throws -> OpenAIVectorStore {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: vectorStorePath(vectorStoreID), headers: betaHeaders, body: body)
        return try JSONDecoder().decode(OpenAIVectorStore.self, from: response.body)
    }

    public func list(_ query: OpenAIVectorStoreListRequest = .init()) async throws -> OpenAICursorPage<OpenAIVectorStore> {
        let response = try await client.send(
            method: "GET",
            path: openAIPath("vector_stores", queryItems: query.queryItems),
            headers: betaHeaders
        )
        return try JSONDecoder().decode(OpenAICursorPage<OpenAIVectorStore>.self, from: response.body)
    }

    public func listAutoPaging(_ query: OpenAIVectorStoreListRequest = .init()) -> OpenAICursorPageSequence<OpenAIVectorStore> {
        OpenAICursorPageSequence(initialCursor: query.after) { after in
            var nextQuery = query
            nextQuery.after = after
            return try await list(nextQuery)
        }
    }

    public func delete(_ vectorStoreID: String) async throws -> OpenAIVectorStoreDeleted {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let response = try await client.send(method: "DELETE", path: vectorStorePath(vectorStoreID), headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStoreDeleted.self, from: response.body)
    }

    public func search(
        _ vectorStoreID: String,
        _ request: OpenAIVectorStoreSearchRequest
    ) async throws -> OpenAIPage<OpenAIVectorStoreSearchResult> {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(
            method: "POST",
            path: "\(vectorStorePath(vectorStoreID))/search",
            headers: betaHeaders,
            body: body
        )
        return try JSONDecoder().decode(OpenAIPage<OpenAIVectorStoreSearchResult>.self, from: response.body)
    }

    private func vectorStorePath(_ vectorStoreID: String) -> String {
        "vector_stores/\(percentEncodedOpenAIPathSegment(vectorStoreID))"
    }
}

public struct OpenAIVectorStoreFilesEndpoint: Sendable {
    private let client: OpenAIClient
    private let betaHeaders = ["OpenAI-Beta": "assistants=v2"]

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(_ vectorStoreID: String, _ request: OpenAIVectorStoreFileCreateRequest) async throws -> OpenAIVectorStoreFile {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: filesPath(vectorStoreID), headers: betaHeaders, body: body)
        return try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: response.body)
    }

    public func new(_ vectorStoreID: String, _ request: OpenAIVectorStoreFileCreateRequest) async throws -> OpenAIVectorStoreFile {
        try await create(vectorStoreID, request)
    }

    public func get(_ vectorStoreID: String, _ fileID: String) async throws -> OpenAIVectorStoreFile {
        try validateIDs(vectorStoreID: vectorStoreID, fileID: fileID)
        let response = try await client.send(method: "GET", path: filePath(vectorStoreID, fileID), headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: response.body)
    }

    public func update(
        _ vectorStoreID: String,
        _ fileID: String,
        _ request: OpenAIVectorStoreFileUpdateRequest
    ) async throws -> OpenAIVectorStoreFile {
        try validateIDs(vectorStoreID: vectorStoreID, fileID: fileID)
        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: filePath(vectorStoreID, fileID), headers: betaHeaders, body: body)
        return try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: response.body)
    }

    public func list(
        _ vectorStoreID: String,
        _ query: OpenAIVectorStoreFileListRequest = .init()
    ) async throws -> OpenAICursorPage<OpenAIVectorStoreFile> {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let response = try await client.send(
            method: "GET",
            path: openAIPath(filesPath(vectorStoreID), queryItems: query.queryItems),
            headers: betaHeaders
        )
        return try JSONDecoder().decode(OpenAICursorPage<OpenAIVectorStoreFile>.self, from: response.body)
    }

    public func listAutoPaging(
        _ vectorStoreID: String,
        _ query: OpenAIVectorStoreFileListRequest = .init()
    ) -> OpenAICursorPageSequence<OpenAIVectorStoreFile> {
        OpenAICursorPageSequence(initialCursor: query.after) { after in
            var nextQuery = query
            nextQuery.after = after
            return try await list(vectorStoreID, nextQuery)
        }
    }

    public func delete(_ vectorStoreID: String, _ fileID: String) async throws -> OpenAIVectorStoreFileDeleted {
        try validateIDs(vectorStoreID: vectorStoreID, fileID: fileID)
        let response = try await client.send(method: "DELETE", path: filePath(vectorStoreID, fileID), headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStoreFileDeleted.self, from: response.body)
    }

    public func content(_ vectorStoreID: String, _ fileID: String) async throws -> OpenAIPage<OpenAIVectorStoreFileContent> {
        try validateIDs(vectorStoreID: vectorStoreID, fileID: fileID)
        let response = try await client.send(method: "GET", path: "\(filePath(vectorStoreID, fileID))/content", headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIPage<OpenAIVectorStoreFileContent>.self, from: response.body)
    }

    private func filesPath(_ vectorStoreID: String) -> String {
        "vector_stores/\(percentEncodedOpenAIPathSegment(vectorStoreID))/files"
    }

    private func filePath(_ vectorStoreID: String, _ fileID: String) -> String {
        "\(filesPath(vectorStoreID))/\(percentEncodedOpenAIPathSegment(fileID))"
    }

    private func validateIDs(vectorStoreID: String, fileID: String) throws {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        guard !fileID.isEmpty else {
            throw OpenAIVectorStoreError.missingFileID
        }
    }
}

public struct OpenAIVectorStoreFileBatchesEndpoint: Sendable {
    private let client: OpenAIClient
    private let betaHeaders = ["OpenAI-Beta": "assistants=v2"]

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func create(
        _ vectorStoreID: String,
        _ request: OpenAIVectorStoreFileBatchCreateRequest
    ) async throws -> OpenAIVectorStoreFileBatch {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        let body = try JSONEncoder().encode(request)
        let response = try await client.send(method: "POST", path: fileBatchesPath(vectorStoreID), headers: betaHeaders, body: body)
        return try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: response.body)
    }

    public func new(
        _ vectorStoreID: String,
        _ request: OpenAIVectorStoreFileBatchCreateRequest
    ) async throws -> OpenAIVectorStoreFileBatch {
        try await create(vectorStoreID, request)
    }

    public func get(_ vectorStoreID: String, _ batchID: String) async throws -> OpenAIVectorStoreFileBatch {
        try validateIDs(vectorStoreID: vectorStoreID, batchID: batchID)
        let response = try await client.send(method: "GET", path: fileBatchPath(vectorStoreID, batchID), headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: response.body)
    }

    public func cancel(_ vectorStoreID: String, _ batchID: String) async throws -> OpenAIVectorStoreFileBatch {
        try validateIDs(vectorStoreID: vectorStoreID, batchID: batchID)
        let response = try await client.send(method: "POST", path: "\(fileBatchPath(vectorStoreID, batchID))/cancel", headers: betaHeaders)
        return try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: response.body)
    }

    public func listFiles(
        _ vectorStoreID: String,
        _ batchID: String,
        _ query: OpenAIVectorStoreFileListRequest = .init()
    ) async throws -> OpenAICursorPage<OpenAIVectorStoreFile> {
        try validateIDs(vectorStoreID: vectorStoreID, batchID: batchID)
        let response = try await client.send(
            method: "GET",
            path: openAIPath("\(fileBatchPath(vectorStoreID, batchID))/files", queryItems: query.queryItems),
            headers: betaHeaders
        )
        return try JSONDecoder().decode(OpenAICursorPage<OpenAIVectorStoreFile>.self, from: response.body)
    }

    public func listFilesAutoPaging(
        _ vectorStoreID: String,
        _ batchID: String,
        _ query: OpenAIVectorStoreFileListRequest = .init()
    ) -> OpenAICursorPageSequence<OpenAIVectorStoreFile> {
        OpenAICursorPageSequence(initialCursor: query.after) { after in
            var nextQuery = query
            nextQuery.after = after
            return try await listFiles(vectorStoreID, batchID, nextQuery)
        }
    }

    private func fileBatchesPath(_ vectorStoreID: String) -> String {
        "vector_stores/\(percentEncodedOpenAIPathSegment(vectorStoreID))/file_batches"
    }

    private func fileBatchPath(_ vectorStoreID: String, _ batchID: String) -> String {
        "\(fileBatchesPath(vectorStoreID))/\(percentEncodedOpenAIPathSegment(batchID))"
    }

    private func validateIDs(vectorStoreID: String, batchID: String) throws {
        guard !vectorStoreID.isEmpty else {
            throw OpenAIVectorStoreError.missingVectorStoreID
        }

        guard !batchID.isEmpty else {
            throw OpenAIVectorStoreError.missingBatchID
        }
    }
}

public enum OpenAIVectorStoreError: Error, Sendable, Equatable {
    case missingVectorStoreID
    case missingFileID
    case missingBatchID
}

public struct OpenAIVectorStore: Decodable, Sendable, Equatable, OpenAIIdentifiablePageItem {
    public let id: String
    public let object: String?
    public let createdAt: Int64?
    public let name: String?
    public let status: OpenAIVectorStoreStatus?
    public let usageBytes: Int64?
    public let fileCounts: OpenAIVectorStoreFileCounts?
    public let metadata: [String: String]?
    public let lastActiveAt: Int64?
    public let expiresAfter: OpenAIVectorStoreExpiresAfter?
    public let expiresAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case id
        case object
        case createdAt = "created_at"
        case name
        case status
        case usageBytes = "usage_bytes"
        case fileCounts = "file_counts"
        case metadata
        case lastActiveAt = "last_active_at"
        case expiresAfter = "expires_after"
        case expiresAt = "expires_at"
    }
}

public struct OpenAIVectorStoreFileCounts: Decodable, Sendable, Equatable {
    public let cancelled: Int64?
    public let completed: Int64?
    public let failed: Int64?
    public let inProgress: Int64?
    public let total: Int64?

    private enum CodingKeys: String, CodingKey {
        case cancelled
        case completed
        case failed
        case inProgress = "in_progress"
        case total
    }
}

public struct OpenAIVectorStoreDeleted: Decodable, Sendable, Equatable {
    public let id: String
    public let deleted: Bool
    public let object: String?
}

public struct OpenAIVectorStoreFile: Decodable, Sendable, Equatable, OpenAIIdentifiablePageItem {
    public let id: String
    public let object: String?
    public let createdAt: Int64?
    public let status: OpenAIVectorStoreFileStatus?
    public let usageBytes: Int64?
    public let vectorStoreID: String?
    public let lastError: OpenAIVectorStoreFileLastError?
    public let attributes: [String: OpenAIJSONValue]?
    public let chunkingStrategy: OpenAIVectorStoreFileChunkingStrategy?

    private enum CodingKeys: String, CodingKey {
        case id
        case object
        case createdAt = "created_at"
        case status
        case usageBytes = "usage_bytes"
        case vectorStoreID = "vector_store_id"
        case lastError = "last_error"
        case attributes
        case chunkingStrategy = "chunking_strategy"
    }
}

public struct OpenAIVectorStoreFileLastError: Decodable, Sendable, Equatable {
    public let code: String?
    public let message: String?
}

public struct OpenAIVectorStoreFileDeleted: Decodable, Sendable, Equatable {
    public let id: String
    public let deleted: Bool
    public let object: String?
}

public struct OpenAIVectorStoreFileContent: Decodable, Sendable, Equatable {
    public let type: OpenAIVectorStoreFileContentType?
    public let text: String?
}

public struct OpenAIVectorStoreFileBatch: Decodable, Sendable, Equatable {
    public let id: String
    public let object: String?
    public let createdAt: Int64?
    public let fileCounts: OpenAIVectorStoreFileBatchFileCounts?
    public let status: OpenAIVectorStoreFileBatchStatus?
    public let vectorStoreID: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case object
        case createdAt = "created_at"
        case fileCounts = "file_counts"
        case status
        case vectorStoreID = "vector_store_id"
    }
}

public struct OpenAIVectorStoreFileBatchFileCounts: Decodable, Sendable, Equatable {
    public let cancelled: Int64?
    public let completed: Int64?
    public let failed: Int64?
    public let inProgress: Int64?
    public let total: Int64?

    private enum CodingKeys: String, CodingKey {
        case cancelled
        case completed
        case failed
        case inProgress = "in_progress"
        case total
    }
}

public struct OpenAIVectorStoreSearchResult: Decodable, Sendable, Equatable {
    public let fileID: String?
    public let filename: String?
    public let score: Double?
    public let attributes: [String: OpenAIJSONValue]?
    public let content: [OpenAIVectorStoreFileContent]?

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case filename
        case score
        case attributes
        case content
    }
}

public struct OpenAIVectorStoreCreateRequest: Encodable, Sendable, Equatable {
    public let fileIDs: [String]?
    public let name: String?
    public let description: String?
    public let expiresAfter: OpenAIVectorStoreExpiresAfter?
    public let chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest?
    public let metadata: [String: String]?

    public init(
        fileIDs: [String]? = nil,
        name: String? = nil,
        description: String? = nil,
        expiresAfter: OpenAIVectorStoreExpiresAfter? = nil,
        chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest? = nil,
        metadata: [String: String]? = nil
    ) {
        self.fileIDs = fileIDs
        self.name = name
        self.description = description
        self.expiresAfter = expiresAfter
        self.chunkingStrategy = chunkingStrategy
        self.metadata = metadata
    }

    private enum CodingKeys: String, CodingKey {
        case fileIDs = "file_ids"
        case name
        case description
        case expiresAfter = "expires_after"
        case chunkingStrategy = "chunking_strategy"
        case metadata
    }
}

public struct OpenAIVectorStoreUpdateRequest: Encodable, Sendable, Equatable {
    public let name: String?
    public let expiresAfter: OpenAIVectorStoreExpiresAfter?
    public let metadata: [String: String]?

    public init(
        name: String? = nil,
        expiresAfter: OpenAIVectorStoreExpiresAfter? = nil,
        metadata: [String: String]? = nil
    ) {
        self.name = name
        self.expiresAfter = expiresAfter
        self.metadata = metadata
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case expiresAfter = "expires_after"
        case metadata
    }
}

public struct OpenAIVectorStoreListRequest: Sendable, Equatable {
    public var after: String?
    public var before: String?
    public var limit: Int64?
    public var order: OpenAIListOrder?

    public init(after: String? = nil, before: String? = nil, limit: Int64? = nil, order: OpenAIListOrder? = nil) {
        self.after = after
        self.before = before
        self.limit = limit
        self.order = order
    }

    internal var queryItems: [URLQueryItem] {
        cursorQueryItems(after: after, before: before, limit: limit, order: order)
    }
}

public struct OpenAIVectorStoreSearchRequest: Encodable, Sendable, Equatable {
    public let query: OpenAIVectorStoreSearchQuery
    public let filters: OpenAIVectorStoreSearchFilter?
    public let rankingOptions: OpenAIVectorStoreSearchRankingOptions?
    public let rewriteQuery: Bool?
    public let maxNumResults: Int64?

    public init(
        query: OpenAIVectorStoreSearchQuery,
        filters: OpenAIVectorStoreSearchFilter? = nil,
        rankingOptions: OpenAIVectorStoreSearchRankingOptions? = nil,
        rewriteQuery: Bool? = nil,
        maxNumResults: Int64? = nil
    ) {
        self.query = query
        self.filters = filters
        self.rankingOptions = rankingOptions
        self.rewriteQuery = rewriteQuery
        self.maxNumResults = maxNumResults
    }

    private enum CodingKeys: String, CodingKey {
        case query
        case filters
        case rankingOptions = "ranking_options"
        case rewriteQuery = "rewrite_query"
        case maxNumResults = "max_num_results"
    }
}

public enum OpenAIVectorStoreSearchQuery: Encodable, Sendable, Equatable {
    case string(String)
    case array([String])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        }
    }
}

public struct OpenAIVectorStoreSearchRankingOptions: Encodable, Sendable, Equatable {
    public let ranker: OpenAIVectorStoreSearchRanker?
    public let scoreThreshold: Double?

    public init(ranker: OpenAIVectorStoreSearchRanker? = nil, scoreThreshold: Double? = nil) {
        self.ranker = ranker
        self.scoreThreshold = scoreThreshold
    }

    private enum CodingKeys: String, CodingKey {
        case ranker
        case scoreThreshold = "score_threshold"
    }
}

public enum OpenAIVectorStoreSearchFilter: Encodable, Sendable, Equatable {
    case comparison(OpenAIVectorStoreSearchComparisonFilter)
    case compound(OpenAIVectorStoreSearchCompoundFilter)

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case let .comparison(filter):
            try filter.encode(to: encoder)
        case let .compound(filter):
            try filter.encode(to: encoder)
        }
    }
}

public struct OpenAIVectorStoreSearchComparisonFilter: Encodable, Sendable, Equatable {
    public let type: OpenAIVectorStoreSearchComparisonFilterType
    public let key: String
    public let value: OpenAIJSONValue

    public init(type: OpenAIVectorStoreSearchComparisonFilterType, key: String, value: OpenAIJSONValue) {
        self.type = type
        self.key = key
        self.value = value
    }
}

public struct OpenAIVectorStoreSearchCompoundFilter: Encodable, Sendable, Equatable {
    public let type: OpenAIVectorStoreSearchCompoundFilterType
    public let filters: [OpenAIVectorStoreSearchFilter]

    public init(type: OpenAIVectorStoreSearchCompoundFilterType, filters: [OpenAIVectorStoreSearchFilter]) {
        self.type = type
        self.filters = filters
    }
}

public struct OpenAIVectorStoreFileCreateRequest: Encodable, Sendable, Equatable {
    public let fileID: String
    public let attributes: [String: OpenAIJSONValue]?
    public let chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest?

    public init(
        fileID: String,
        attributes: [String: OpenAIJSONValue]? = nil,
        chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest? = nil
    ) {
        self.fileID = fileID
        self.attributes = attributes
        self.chunkingStrategy = chunkingStrategy
    }

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case attributes
        case chunkingStrategy = "chunking_strategy"
    }
}

public struct OpenAIVectorStoreFileBatchCreateRequest: Encodable, Sendable, Equatable {
    public let attributes: [String: OpenAIJSONValue]?
    public let chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest?
    public let fileIDs: [String]?
    public let files: [OpenAIVectorStoreFileBatchCreateFile]?

    public init(
        attributes: [String: OpenAIJSONValue]? = nil,
        chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest? = nil,
        fileIDs: [String]? = nil,
        files: [OpenAIVectorStoreFileBatchCreateFile]? = nil
    ) {
        self.attributes = attributes
        self.chunkingStrategy = chunkingStrategy
        self.fileIDs = fileIDs
        self.files = files
    }

    private enum CodingKeys: String, CodingKey {
        case attributes
        case chunkingStrategy = "chunking_strategy"
        case fileIDs = "file_ids"
        case files
    }
}

public struct OpenAIVectorStoreFileBatchCreateFile: Encodable, Sendable, Equatable {
    public let fileID: String
    public let attributes: [String: OpenAIJSONValue]?
    public let chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest?

    public init(
        fileID: String,
        attributes: [String: OpenAIJSONValue]? = nil,
        chunkingStrategy: OpenAIVectorStoreChunkingStrategyRequest? = nil
    ) {
        self.fileID = fileID
        self.attributes = attributes
        self.chunkingStrategy = chunkingStrategy
    }

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case attributes
        case chunkingStrategy = "chunking_strategy"
    }
}

public struct OpenAIVectorStoreFileUpdateRequest: Encodable, Sendable, Equatable {
    public let attributes: [String: OpenAIJSONValue]?

    public init(attributes: [String: OpenAIJSONValue]? = nil) {
        self.attributes = attributes
    }
}

public typealias OpenAIVectorStoreFileBatchListFilesRequest = OpenAIVectorStoreFileListRequest

public struct OpenAIVectorStoreFileListRequest: Sendable, Equatable {
    public var after: String?
    public var before: String?
    public var limit: Int64?
    public var filter: OpenAIVectorStoreFileListFilter?
    public var order: OpenAIListOrder?

    public init(
        after: String? = nil,
        before: String? = nil,
        limit: Int64? = nil,
        filter: OpenAIVectorStoreFileListFilter? = nil,
        order: OpenAIListOrder? = nil
    ) {
        self.after = after
        self.before = before
        self.limit = limit
        self.filter = filter
        self.order = order
    }

    internal var queryItems: [URLQueryItem] {
        var items = cursorQueryItems(after: after, before: before, limit: limit, order: order)
        if let filter {
            items.append(URLQueryItem(name: "filter", value: filter.rawValue))
        }
        return items
    }
}

public struct OpenAIVectorStoreExpiresAfter: Codable, Sendable, Equatable {
    public let anchor: OpenAIVectorStoreExpiresAfterAnchor
    public let days: Int64

    public init(anchor: OpenAIVectorStoreExpiresAfterAnchor, days: Int64) {
        self.anchor = anchor
        self.days = days
    }
}

public enum OpenAIVectorStoreChunkingStrategyRequest: Encodable, Sendable, Equatable {
    case auto
    case `static`(maxChunkSizeTokens: Int64, chunkOverlapTokens: Int64)

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .auto:
            try container.encode("auto", forKey: .type)
        case let .static(maxChunkSizeTokens, chunkOverlapTokens):
            try container.encode("static", forKey: .type)
            try container.encode(
                StaticConfiguration(maxChunkSizeTokens: maxChunkSizeTokens, chunkOverlapTokens: chunkOverlapTokens),
                forKey: .static
            )
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case `static`
    }
}

public enum OpenAIVectorStoreFileChunkingStrategy: Decodable, Sendable, Equatable {
    case auto
    case `static`(maxChunkSizeTokens: Int64?, chunkOverlapTokens: Int64?)
    case other(type: String)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "auto":
            self = .auto
        case "static":
            let configuration = try container.decodeIfPresent(StaticConfiguration.self, forKey: .static)
            self = .static(
                maxChunkSizeTokens: configuration?.maxChunkSizeTokens,
                chunkOverlapTokens: configuration?.chunkOverlapTokens
            )
        default:
            self = .other(type: type)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case `static`
    }
}

private struct StaticConfiguration: Codable, Sendable, Equatable {
    let maxChunkSizeTokens: Int64?
    let chunkOverlapTokens: Int64?

    init(maxChunkSizeTokens: Int64?, chunkOverlapTokens: Int64?) {
        self.maxChunkSizeTokens = maxChunkSizeTokens
        self.chunkOverlapTokens = chunkOverlapTokens
    }

    private enum CodingKeys: String, CodingKey {
        case maxChunkSizeTokens = "max_chunk_size_tokens"
        case chunkOverlapTokens = "chunk_overlap_tokens"
    }
}

public struct OpenAIVectorStoreStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let expired = Self(rawValue: "expired")
    public static let inProgress = Self(rawValue: "in_progress")
    public static let completed = Self(rawValue: "completed")
}

public struct OpenAIVectorStoreFileStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let inProgress = Self(rawValue: "in_progress")
    public static let completed = Self(rawValue: "completed")
    public static let cancelled = Self(rawValue: "cancelled")
    public static let failed = Self(rawValue: "failed")
}

public struct OpenAIVectorStoreFileBatchStatus: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let inProgress = Self(rawValue: "in_progress")
    public static let completed = Self(rawValue: "completed")
    public static let cancelled = Self(rawValue: "cancelled")
    public static let failed = Self(rawValue: "failed")
}

public struct OpenAIVectorStoreFileContentType: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let text = Self(rawValue: "text")
}

public struct OpenAIVectorStoreExpiresAfterAnchor: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let lastActiveAt = Self(rawValue: "last_active_at")
}

public struct OpenAIVectorStoreFileListFilter: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let inProgress = Self(rawValue: "in_progress")
    public static let completed = Self(rawValue: "completed")
    public static let failed = Self(rawValue: "failed")
    public static let cancelled = Self(rawValue: "cancelled")
}

public struct OpenAIVectorStoreSearchComparisonFilterType: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let eq = Self(rawValue: "eq")
    public static let ne = Self(rawValue: "ne")
    public static let gt = Self(rawValue: "gt")
    public static let gte = Self(rawValue: "gte")
    public static let lt = Self(rawValue: "lt")
    public static let lte = Self(rawValue: "lte")
    public static let `in` = Self(rawValue: "in")
    public static let nin = Self(rawValue: "nin")
}

public struct OpenAIVectorStoreSearchCompoundFilterType: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let and = Self(rawValue: "and")
    public static let or = Self(rawValue: "or")
}

public struct OpenAIVectorStoreSearchRanker: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(rawValue) }
    public static let auto = Self(rawValue: "auto")
    public static let `none` = Self(rawValue: "none")
    public static let default2024_11_15 = Self(rawValue: "default-2024-11-15")
}

private func cursorQueryItems(after: String?, before: String?, limit: Int64?, order: OpenAIListOrder?) -> [URLQueryItem] {
    var items: [URLQueryItem] = []
    if let after {
        items.append(URLQueryItem(name: "after", value: after))
    }
    if let before {
        items.append(URLQueryItem(name: "before", value: before))
    }
    if let limit {
        items.append(URLQueryItem(name: "limit", value: String(limit)))
    }
    if let order {
        items.append(URLQueryItem(name: "order", value: order.rawValue))
    }
    return items
}
