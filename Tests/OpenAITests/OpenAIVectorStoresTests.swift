@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIVectorStoresTests {
    @Test
    func vectorStoresCreateEncodesOptionalParametersAndBetaHeader() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let store = try await client.vectorStores.create(OpenAIVectorStoreCreateRequest(
            fileIDs: ["file_1", "file_2"],
            name: "Docs",
            description: "Searchable documentation",
            expiresAfter: OpenAIVectorStoreExpiresAfter(anchor: .lastActiveAt, days: 7),
            chunkingStrategy: .static(maxChunkSizeTokens: 800, chunkOverlapTokens: 120),
            metadata: ["team": "agents", "priority": "high"]
        ))

        #expect(store.id == "vs_123")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/vector_stores")
        #expect(request.headers["OpenAI-Beta"] == "assistants=v2")
        let body = try jsonObject(request.body)
        #expect(body["file_ids"] as? [String] == ["file_1", "file_2"])
        #expect(body["name"] as? String == "Docs")
        #expect(body["description"] as? String == "Searchable documentation")
        #expect((body["expires_after"] as? [String: Any])?["anchor"] as? String == "last_active_at")
        #expect((body["expires_after"] as? [String: Any])?["days"] as? Int == 7)
        let chunking = try #require(body["chunking_strategy"] as? [String: Any])
        #expect(chunking["type"] as? String == "static")
        #expect((chunking["static"] as? [String: Any])?["max_chunk_size_tokens"] as? Int == 800)
        #expect((chunking["static"] as? [String: Any])?["chunk_overlap_tokens"] as? Int == 120)
        #expect((body["metadata"] as? [String: Any])?["team"] as? String == "agents")
        #expect((body["metadata"] as? [String: Any])?["priority"] as? String == "high")
    }

    @Test
    func vectorStoresNewAliasesCreate() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreResponse(id: "vs_new"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let store = try await client.vectorStores.new(OpenAIVectorStoreCreateRequest(name: "Alias"))

        #expect(store.id == "vs_new")
        #expect(transport.requests.first?.method == "POST")
        #expect(transport.requests.first?.url.absoluteString == "https://api.openai.com/v1/vector_stores")
    }

    @Test
    func fileBatchesCreateAndNewUseExpectedPathMethodHeaderAndBody() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileBatchResponse(id: "vsfb_create"))
        transport.enqueueResponse(vectorStoreFileBatchResponse(id: "vsfb_new"))
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let request = OpenAIVectorStoreFileBatchCreateRequest(
            attributes: ["topic": .string("docs"), "year": .integer(2026), "active": .bool(true)],
            chunkingStrategy: .static(maxChunkSizeTokens: 800, chunkOverlapTokens: 120),
            fileIDs: ["file_1", "file_2"],
            files: [
                .init(
                    fileID: "file_3",
                    attributes: ["section": .string("api"), "rank": .integer(1), "public": .bool(false)],
                    chunkingStrategy: .auto
                ),
            ]
        )

        let created = try await client.vectorStores.fileBatches.create("vs_123", request)
        let new = try await client.vectorStores.fileBatches.new("vs_123", request)

        #expect(created.id == "vsfb_create")
        #expect(new.id == "vsfb_new")
        #expect(transport.requests.map { "\($0.method) \($0.url.absoluteString)" } == [
            "POST https://api.openai.com/v1/vector_stores/vs_123/file_batches",
            "POST https://api.openai.com/v1/vector_stores/vs_123/file_batches",
        ])
        #expect(transport.requests.allSatisfy { $0.headers["OpenAI-Beta"] == "assistants=v2" })

        let body = try jsonObject(try #require(transport.requests.first?.body))
        #expect(body["file_ids"] as? [String] == ["file_1", "file_2"])
        #expect((body["attributes"] as? [String: Any])?["topic"] as? String == "docs")
        #expect((body["attributes"] as? [String: Any])?["year"] as? Int == 2026)
        #expect((body["attributes"] as? [String: Any])?["active"] as? Bool == true)
        let chunking = try #require(body["chunking_strategy"] as? [String: Any])
        #expect(chunking["type"] as? String == "static")
        #expect((chunking["static"] as? [String: Any])?["max_chunk_size_tokens"] as? Int == 800)
        #expect((chunking["static"] as? [String: Any])?["chunk_overlap_tokens"] as? Int == 120)
        let file = try #require((body["files"] as? [[String: Any]])?.first)
        #expect(file["file_id"] as? String == "file_3")
        #expect((file["attributes"] as? [String: Any])?["section"] as? String == "api")
        #expect((file["attributes"] as? [String: Any])?["rank"] as? Int == 1)
        #expect((file["attributes"] as? [String: Any])?["public"] as? Bool == false)
        #expect((file["chunking_strategy"] as? [String: Any])?["type"] as? String == "auto")
    }

    @Test
    func fileBatchGetCancelAndListFilesUseExpectedMethodPathAndBetaHeader() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileBatchResponse())
        transport.enqueueResponse(vectorStoreFileBatchResponse(status: "cancelled"))
        transport.enqueueResponse(vectorStoreFileListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.fileBatches.get("vs_123", "vsfb_123")
        _ = try await client.vectorStores.fileBatches.cancel("vs_123", "vsfb_123")
        _ = try await client.vectorStores.fileBatches.listFiles("vs_123", "vsfb_123")

        #expect(transport.requests.map { "\($0.method) \($0.url.absoluteString)" } == [
            "GET https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123",
            "POST https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123/cancel",
            "GET https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123/files",
        ])
        #expect(transport.requests.allSatisfy { $0.headers["OpenAI-Beta"] == "assistants=v2" })
    }

    @Test
    func fileBatchIDsAreEscapedAsSinglePathSegments() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileBatchResponse(id: "batch/one?"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.fileBatches.get("vs/one?", "batch/one?")

        #expect(transport.requests.first?.url.absoluteString == "https://api.openai.com/v1/vector_stores/vs%2Fone%3F/file_batches/batch%2Fone%3F")
    }

    @Test
    func emptyVectorStoreIDAndBatchIDFailBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectVectorStoreError(.missingVectorStoreID) {
            _ = try await client.vectorStores.fileBatches.create("", .init(fileIDs: ["file_123"]))
        }
        await expectVectorStoreError(.missingBatchID) {
            _ = try await client.vectorStores.fileBatches.get("vs_123", "")
        }
        await expectVectorStoreError(.missingBatchID) {
            _ = try await client.vectorStores.fileBatches.listFiles("vs_123", "")
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func fileBatchListFilesIncludesFilterAndCursorQueryIncludingZeroLimit() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.fileBatches.listFiles(
            "vs_123",
            "vsfb_123",
            .init(after: "after/id", before: "before?", limit: 0, filter: .failed, order: .desc)
        )

        #expect(transport.requests.first?.url.absoluteString == "https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123/files?after=after%2Fid&before=before%3F&limit=0&order=desc&filter=failed")
    }

    @Test
    func fileBatchListFilesAutoPagingPreservesOriginalQueryAndOnlyOverridesAfter() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileListResponse(id: "file_1", lastID: "file_1", hasMore: true))
        transport.enqueueResponse(vectorStoreFileListResponse(id: "file_2", lastID: "file_2", hasMore: false))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        var ids: [String] = []
        for try await file in client.vectorStores.fileBatches.listFilesAutoPaging(
            "vs_123",
            "vsfb_123",
            .init(after: "file_start", before: "file_end", limit: 2, filter: .completed, order: .asc)
        ) {
            ids.append(file.id)
        }

        #expect(ids == ["file_1", "file_2"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123/files?after=file_start&before=file_end&limit=2&order=asc&filter=completed",
            "https://api.openai.com/v1/vector_stores/vs_123/file_batches/vsfb_123/files?after=file_1&before=file_end&limit=2&order=asc&filter=completed",
        ])
    }

    @Test
    func everyStageAEndpointUsesExpectedMethodPathAndBetaHeader() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let responses: [OpenAIHTTPResponse] = [
            vectorStoreResponse(), vectorStoreResponse(), vectorStoreResponse(), vectorStoreListResponse(),
            deletedVectorStoreResponse(), searchResponse(), vectorStoreFileResponse(), vectorStoreFileResponse(),
            vectorStoreFileResponse(), vectorStoreFileResponse(), vectorStoreFileListResponse(),
            deletedVectorStoreFileResponse(), fileContentResponse(),
        ]
        for response in responses {
            transport.enqueueResponse(response)
        }

        _ = try await client.vectorStores.create(.init())
        _ = try await client.vectorStores.get("vs_123")
        _ = try await client.vectorStores.update("vs_123", .init(name: "Renamed"))
        _ = try await client.vectorStores.list()
        _ = try await client.vectorStores.delete("vs_123")
        _ = try await client.vectorStores.search("vs_123", .init(query: .string("policy")))
        _ = try await client.vectorStores.files.create("vs_123", .init(fileID: "file_123"))
        _ = try await client.vectorStores.files.new("vs_123", .init(fileID: "file_123"))
        _ = try await client.vectorStores.files.get("vs_123", "file_123")
        _ = try await client.vectorStores.files.update("vs_123", "file_123", .init(attributes: ["k": .string("v")]))
        _ = try await client.vectorStores.files.list("vs_123")
        _ = try await client.vectorStores.files.delete("vs_123", "file_123")
        _ = try await client.vectorStores.files.content("vs_123", "file_123")

        #expect(transport.requests.map { "\($0.method) \($0.url.absoluteString)" } == [
            "POST https://api.openai.com/v1/vector_stores",
            "GET https://api.openai.com/v1/vector_stores/vs_123",
            "POST https://api.openai.com/v1/vector_stores/vs_123",
            "GET https://api.openai.com/v1/vector_stores",
            "DELETE https://api.openai.com/v1/vector_stores/vs_123",
            "POST https://api.openai.com/v1/vector_stores/vs_123/search",
            "POST https://api.openai.com/v1/vector_stores/vs_123/files",
            "POST https://api.openai.com/v1/vector_stores/vs_123/files",
            "GET https://api.openai.com/v1/vector_stores/vs_123/files/file_123",
            "POST https://api.openai.com/v1/vector_stores/vs_123/files/file_123",
            "GET https://api.openai.com/v1/vector_stores/vs_123/files",
            "DELETE https://api.openai.com/v1/vector_stores/vs_123/files/file_123",
            "GET https://api.openai.com/v1/vector_stores/vs_123/files/file_123/content",
        ])
        #expect(transport.requests.allSatisfy { $0.headers["OpenAI-Beta"] == "assistants=v2" })
    }

    @Test
    func vectorStoreAndFileIDsAreEscapedAsSinglePathSegments() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreResponse(id: "vs/one?"))
        transport.enqueueResponse(vectorStoreFileResponse(id: "file/one?"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.get("vs/one?")
        _ = try await client.vectorStores.files.get("vs/one?", "file/one?")

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/vector_stores/vs%2Fone%3F",
            "https://api.openai.com/v1/vector_stores/vs%2Fone%3F/files/file%2Fone%3F",
        ])
    }

    @Test
    func emptyVectorStoreIDAndFileIDFailBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectVectorStoreError(.missingVectorStoreID) {
            _ = try await client.vectorStores.get("")
        }
        await expectVectorStoreError(.missingVectorStoreID) {
            _ = try await client.vectorStores.files.create("", .init(fileID: "file_123"))
        }
        await expectVectorStoreError(.missingFileID) {
            _ = try await client.vectorStores.files.get("vs_123", "")
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func vectorStoreListEncodesQueryIncludingZeroLimit() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreListResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.list(.init(after: "after/id", before: "before?", limit: 0, order: .desc))

        #expect(transport.requests.first?.url.absoluteString == "https://api.openai.com/v1/vector_stores?after=after%2Fid&before=before%3F&limit=0&order=desc")
    }

    @Test
    func fileListIncludesFilterAndCursorAutoPagingPreservesOriginalQuery() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreFileListResponse(id: "file_1", lastID: "file_1", hasMore: true))
        transport.enqueueResponse(vectorStoreFileListResponse(id: "file_2", lastID: "file_2", hasMore: false))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        var ids: [String] = []
        for try await file in client.vectorStores.files.listAutoPaging(
            "vs_123",
            .init(after: "file_start", before: "file_end", limit: 2, filter: .completed, order: .asc)
        ) {
            ids.append(file.id)
        }

        #expect(ids == ["file_1", "file_2"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/vector_stores/vs_123/files?after=file_start&before=file_end&limit=2&order=asc&filter=completed",
            "https://api.openai.com/v1/vector_stores/vs_123/files?after=file_1&before=file_end&limit=2&order=asc&filter=completed",
        ])
    }

    @Test
    func vectorStoreCursorAutoPagingPreservesOriginalQueryAndOnlyOverridesAfter() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(vectorStoreListResponse(id: "vs_1", lastID: "vs_1", hasMore: true))
        transport.enqueueResponse(vectorStoreListResponse(id: "vs_2", lastID: "vs_2", hasMore: false))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        var ids: [String] = []
        for try await store in client.vectorStores.listAutoPaging(.init(after: "vs_start", before: "vs_end", limit: 2, order: .desc)) {
            ids.append(store.id)
        }

        #expect(ids == ["vs_1", "vs_2"])
        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/vector_stores?after=vs_start&before=vs_end&limit=2&order=desc",
            "https://api.openai.com/v1/vector_stores?after=vs_1&before=vs_end&limit=2&order=desc",
        ])
    }

    @Test
    func searchEncodesStringAndArrayQueryFiltersRankingRewriteAndMaxResults() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(searchResponse())
        transport.enqueueResponse(searchResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.vectorStores.search("vs_123", .init(
            query: .string("policy"),
            filters: .comparison(.init(type: .eq, key: "topic", value: .string("security"))),
            rankingOptions: .init(ranker: .default2024_11_15, scoreThreshold: 0.35),
            rewriteQuery: true,
            maxNumResults: 5
        ))
        _ = try await client.vectorStores.search("vs_123", .init(
            query: .array(["policy", "security"]),
            filters: .compound(.init(type: .and, filters: [
                .comparison(.init(type: .gte, key: "year", value: .integer(2024))),
                .comparison(.init(type: .nin, key: "status", value: .array([.string("draft")]))),
            ]))
        ))

        let firstBody = try jsonObject(try #require(transport.requests.first?.body))
        #expect(firstBody["query"] as? String == "policy")
        #expect((firstBody["filters"] as? [String: Any])?["type"] as? String == "eq")
        #expect((firstBody["ranking_options"] as? [String: Any])?["ranker"] as? String == "default-2024-11-15")
        #expect((firstBody["ranking_options"] as? [String: Any])?["score_threshold"] as? Double == 0.35)
        #expect(firstBody["rewrite_query"] as? Bool == true)
        #expect(firstBody["max_num_results"] as? Int == 5)

        let secondBody = try jsonObject(try #require(transport.requests.last?.body))
        #expect(secondBody["query"] as? [String] == ["policy", "security"])
        let compound = try #require(secondBody["filters"] as? [String: Any])
        #expect(compound["type"] as? String == "and")
        #expect((compound["filters"] as? [[String: Any]])?.map { $0["type"] as? String } == ["gte", "nin"])
    }

    @Test
    func decodeFixturesForVectorStoreFileSearchContentAndDeletedResponses() throws {
        let store = try JSONDecoder().decode(OpenAIVectorStore.self, from: vectorStoreData())
        #expect(store.id == "vs_123")
        #expect(store.object == "vector_store")
        #expect(store.status == .completed)
        #expect(store.usageBytes == 42)
        #expect(store.fileCounts?.inProgress == 1)
        #expect(store.metadata?["team"] == "agents")
        #expect(store.lastActiveAt == 1_700_000_100)
        #expect(store.expiresAfter?.anchor == .lastActiveAt)
        #expect(store.expiresAt == 1_700_086_400)

        let file = try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: vectorStoreFileData())
        #expect(file.id == "file_123")
        #expect(file.status == .completed)
        #expect(file.vectorStoreID == "vs_123")
        #expect(file.lastError?.code == "server_error")
        #expect(file.attributes?["year"] == .integer(2025))
        #expect(file.chunkingStrategy == .static(maxChunkSizeTokens: 800, chunkOverlapTokens: 120))
        let unknown = try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: Data(#"{"id":"file_unknown","chunking_strategy":{"type":"future"}}"#.utf8))
        #expect(unknown.chunkingStrategy == .other(type: "future"))

        let search = try JSONDecoder().decode(OpenAIPage<OpenAIVectorStoreSearchResult>.self, from: searchData())
        #expect(search.object == "vector_store.search_results.page")
        #expect(search.data.first?.fileID == "file_123")
        #expect(search.data.first?.content?.first?.text == "hello")

        let content = try JSONDecoder().decode(OpenAIPage<OpenAIVectorStoreFileContent>.self, from: fileContentData())
        #expect(content.data.first == OpenAIVectorStoreFileContent(type: .text, text: "hello"))

        let batch = try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: vectorStoreFileBatchData())
        #expect(batch.id == "vsfb_123")
        #expect(batch.object == "vector_store.files_batch")
        #expect(batch.createdAt == 1_700_000_000)
        #expect(batch.fileCounts?.cancelled == 1)
        #expect(batch.fileCounts?.completed == 2)
        #expect(batch.fileCounts?.failed == 3)
        #expect(batch.fileCounts?.inProgress == 4)
        #expect(batch.fileCounts?.total == 10)
        #expect(batch.status == .inProgress)
        #expect(batch.vectorStoreID == "vs_123")

        let deletedStore = try JSONDecoder().decode(OpenAIVectorStoreDeleted.self, from: Data(#"{"id":"vs_123","deleted":true,"object":"vector_store.deleted"}"#.utf8))
        let deletedFile = try JSONDecoder().decode(OpenAIVectorStoreFileDeleted.self, from: Data(#"{"id":"file_123","deleted":true,"object":"vector_store.file.deleted"}"#.utf8))
        #expect(deletedStore.deleted)
        #expect(deletedFile.deleted)
    }

    @Test
    func rawStringTypesEncodeAndDecodeAsJSONStringValues() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreStatus.inProgress), as: UTF8.self) == #""in_progress""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreFileStatus.cancelled), as: UTF8.self) == #""cancelled""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreFileBatchStatus.completed), as: UTF8.self) == #""completed""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreFileListFilter.failed), as: UTF8.self) == #""failed""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreSearchComparisonFilterType.nin), as: UTF8.self) == #""nin""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreSearchCompoundFilterType.or), as: UTF8.self) == #""or""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreSearchRanker.auto), as: UTF8.self) == #""auto""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreSearchRanker.none), as: UTF8.self) == #""none""#)
        #expect(String(decoding: try encoder.encode(OpenAIVectorStoreSearchRanker.default2024_11_15), as: UTF8.self) == #""default-2024-11-15""#)
        #expect(!String(decoding: try encoder.encode(OpenAIVectorStoreStatus.completed), as: UTF8.self).contains("rawValue"))

        #expect(try decoder.decode(OpenAIVectorStoreStatus.self, from: Data(#""expired""#.utf8)) == .expired)
        #expect(try decoder.decode(OpenAIVectorStoreFileStatus.self, from: Data(#""failed""#.utf8)) == .failed)
        #expect(try decoder.decode(OpenAIVectorStoreFileBatchStatus.self, from: Data(#""cancelled""#.utf8)) == .cancelled)
        #expect(try decoder.decode(OpenAIVectorStoreSearchComparisonFilterType.self, from: Data(#""lte""#.utf8)) == .lte)
        #expect(try decoder.decode(OpenAIVectorStoreSearchCompoundFilterType.self, from: Data(#""and""#.utf8)) == .and)
    }

    @Test
    func vectorStoreTypesAreSendable() throws {
        assertSendable(OpenAIVectorStoreError.missingVectorStoreID)
        assertSendable(OpenAIVectorStoreCreateRequest(name: "Docs", chunkingStrategy: .auto, metadata: ["k": "v"]))
        assertSendable(OpenAIVectorStoreUpdateRequest(name: "Docs"))
        assertSendable(OpenAIVectorStoreListRequest(after: "vs_1", before: "vs_2", limit: 0, order: .asc))
        assertSendable(OpenAIVectorStoreSearchRequest(query: .array(["a"]), filters: .comparison(.init(type: .in, key: "k", value: .array([.string("v")])))))
        assertSendable(OpenAIVectorStoreFileCreateRequest(fileID: "file_123", chunkingStrategy: .static(maxChunkSizeTokens: 800, chunkOverlapTokens: 120)))
        assertSendable(OpenAIVectorStoreFileBatchCreateRequest(
            attributes: ["flag": .bool(true)],
            chunkingStrategy: .auto,
            fileIDs: ["file_123"],
            files: [.init(fileID: "file_456", attributes: ["score": .number(1.5)], chunkingStrategy: .static(maxChunkSizeTokens: 800, chunkOverlapTokens: 120))]
        ))
        assertSendable(OpenAIVectorStoreFileUpdateRequest(attributes: ["k": .bool(true)]))
        assertSendable(OpenAIVectorStoreFileListRequest(filter: .inProgress))
        assertSendable(OpenAIVectorStoreFileBatchStatus.failed)
        assertSendable(try JSONDecoder().decode(OpenAIVectorStore.self, from: vectorStoreData()))
        assertSendable(try JSONDecoder().decode(OpenAIVectorStoreFile.self, from: vectorStoreFileData()))
        assertSendable(try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: vectorStoreFileBatchData()))
        assertSendable(try #require(try JSONDecoder().decode(OpenAIVectorStoreFileBatch.self, from: vectorStoreFileBatchData()).fileCounts))
        assertSendable(try JSONDecoder().decode(OpenAIPage<OpenAIVectorStoreSearchResult>.self, from: searchData()))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func expectVectorStoreError(_ expected: OpenAIVectorStoreError, _ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected \(expected)")
        } catch let error as OpenAIVectorStoreError where error == expected {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func jsonObject(_ body: Data?) throws -> [String: Any] {
        try jsonObject(try #require(body))
    }

    private func jsonObject(_ body: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func vectorStoreResponse(id: String = "vs_123") -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"\#(id)"}"#.utf8))
    }

    private func vectorStoreFileResponse(id: String = "file_123") -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"\#(id)"}"#.utf8))
    }

    private func vectorStoreFileBatchResponse(id: String = "vsfb_123", status: String = "in_progress") -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"\#(id)","status":"\#(status)"}"#.utf8))
    }

    private func deletedVectorStoreResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"vs_123","deleted":true,"object":"vector_store.deleted"}"#.utf8))
    }

    private func deletedVectorStoreFileResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"id":"file_123","deleted":true,"object":"vector_store.file.deleted"}"#.utf8))
    }

    private func vectorStoreListResponse(id: String = "vs_123", lastID: String = "vs_123", hasMore: Bool = false) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: cursorPageData(id: id, lastID: lastID, hasMore: hasMore))
    }

    private func vectorStoreFileListResponse(id: String = "file_123", lastID: String = "file_123", hasMore: Bool = false) -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: cursorPageData(id: id, lastID: lastID, hasMore: hasMore))
    }

    private func searchResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: searchData())
    }

    private func fileContentResponse() -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(statusCode: 200, headers: [:], body: fileContentData())
    }

    private func cursorPageData(id: String, lastID: String, hasMore: Bool) -> Data {
        Data("""
        {"object":"list","data":[{"id":"\(id)"}],"first_id":"\(id)","last_id":"\(lastID)","has_more":\(hasMore)}
        """.utf8)
    }

    private func vectorStoreData() -> Data {
        Data("""
        {
          "id": "vs_123",
          "object": "vector_store",
          "created_at": 1700000000,
          "name": "Docs",
          "status": "completed",
          "usage_bytes": 42,
          "file_counts": {"cancelled":0,"completed":2,"failed":0,"in_progress":1,"total":3},
          "metadata": {"team":"agents"},
          "last_active_at": 1700000100,
          "expires_after": {"anchor":"last_active_at","days":7},
          "expires_at": 1700086400
        }
        """.utf8)
    }

    private func vectorStoreFileData() -> Data {
        Data("""
        {
          "id": "file_123",
          "object": "vector_store.file",
          "created_at": 1700000000,
          "status": "completed",
          "usage_bytes": 99,
          "vector_store_id": "vs_123",
          "last_error": {"code":"server_error","message":"try again"},
          "attributes": {"year":2025},
          "chunking_strategy": {"type":"static","static":{"max_chunk_size_tokens":800,"chunk_overlap_tokens":120}}
        }
        """.utf8)
    }

    private func vectorStoreFileBatchData() -> Data {
        Data("""
        {
          "id": "vsfb_123",
          "object": "vector_store.files_batch",
          "created_at": 1700000000,
          "file_counts": {"cancelled":1,"completed":2,"failed":3,"in_progress":4,"total":10},
          "status": "in_progress",
          "vector_store_id": "vs_123"
        }
        """.utf8)
    }

    private func searchData() -> Data {
        Data("""
        {
          "object": "vector_store.search_results.page",
          "data": [
            {
              "file_id": "file_123",
              "filename": "notes.md",
              "score": 0.98,
              "attributes": {"topic":"security"},
              "content": [{"type":"text","text":"hello"}]
            }
          ]
        }
        """.utf8)
    }

    private func fileContentData() -> Data {
        Data(#"{"object":"vector_store.file_content.page","data":[{"type":"text","text":"hello"}]}"#.utf8)
    }
}
