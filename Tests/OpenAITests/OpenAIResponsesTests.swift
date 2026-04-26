@testable import OpenAI
import Foundation
import OpenAITesting
import Testing

struct OpenAIResponsesTests {
    @Test
    func responsesCreateSendsPOSTToResponsesWithManagedHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(
            apiKey: "key",
            organization: "org_123",
            project: "proj_123",
            transport: transport
        )

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.headers["OpenAI-Organization"] == "org_123")
        #expect(request.headers["OpenAI-Project"] == "proj_123")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == "application/json")
    }

    @Test
    func responsesCreateEncodesMinimalStringInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["model"] as? String == "gpt-4.1-mini")
        #expect(object?["input"] as? String == "Hello")
        #expect(object?.keys.sorted() == ["input", "model"])
    }

    @Test
    func responsesCreateStreamingSendsStreamTrueAndEventStreamHeaders() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.completed","response":{"id":"resp_123"}}"#.utf8)),
        ])
        let client = OpenAIClient(
            configuration: OpenAIConfiguration(apiKey: "key", requestTimeout: 10),
            transport: transport
        )

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        #expect(events.count == 1)
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["model"] as? String == "gpt-4.1-mini")
        #expect(object?["input"] as? String == "Hello")
        #expect(object?["stream"] as? Bool == true)
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(request.headers["X-Stainless-Retry-Count"] == "0")
        #expect(request.headers["X-Stainless-Timeout"] == "10")
        #expect(request.timeout == 10)
    }

    @Test
    func responsesCreateNonStreamingBodyStillOmitsStream() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(object?["stream"] == nil)
        #expect(object?["prompt"] == nil)
    }

    @Test
    func responsesCreateEncodesPrompt() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let variables: [String: OpenAIResponsePromptVariable] = ["city": "Sydney"]

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            prompt: OpenAIResponsePrompt(
                id: "pmpt_123",
                version: "1",
                variables: variables
            )
        ))

        let object = try requestObject(from: transport)
        let prompt = try #require(object["prompt"] as? [String: Any])
        #expect(prompt["id"] as? String == "pmpt_123")
        #expect(prompt["version"] as? String == "1")
        #expect(prompt["variables"] as? [String: String] == ["city": "Sydney"])
        #expect(object["model"] == nil)
    }

    @Test
    func responsesCreateEncodesPromptVariablesAsStringsAndInputContent() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            prompt: OpenAIResponsePrompt(
                id: "pmpt_123",
                variables: [
                    "city": "Sydney",
                    "summary": .inputText("Summarize this."),
                    "image": .inputImage(OpenAIResponseInputImageContent(
                        imageURL: "https://example.com/image.png",
                        detail: "high"
                    )),
                    "file": .inputFile(OpenAIResponseInputFileContent(
                        fileID: "file_doc",
                        filename: "file.pdf",
                        detail: "low"
                    )),
                ]
            )
        ))

        let object = try requestObject(from: transport)
        let prompt = try #require(object["prompt"] as? [String: Any])
        let variables = try #require(prompt["variables"] as? [String: Any])
        #expect(variables["city"] as? String == "Sydney")
        let text = try #require(variables["summary"] as? [String: Any])
        #expect(text["type"] as? String == "input_text")
        #expect(text["text"] as? String == "Summarize this.")
        let image = try #require(variables["image"] as? [String: Any])
        #expect(image["type"] as? String == "input_image")
        #expect(image["image_url"] as? String == "https://example.com/image.png")
        #expect(image["detail"] as? String == "high")
        let file = try #require(variables["file"] as? [String: Any])
        #expect(file["type"] as? String == "input_file")
        #expect(file["file_id"] as? String == "file_doc")
        #expect(file["filename"] as? String == "file.pdf")
        #expect(file["detail"] as? String == "low")
    }

    @Test
    func responsesCreateEncodesOptionalAgentsFields() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            instructions: "Be precise.",
            previousResponseID: "resp_prev",
            conversation: "conv_123",
            maxOutputTokens: 128,
            parallelToolCalls: true,
            maxToolCalls: 2,
            temperature: 0.25,
            topP: 0.9,
            store: false,
            truncation: .auto,
            reasoning: OpenAIResponseReasoning(effort: .minimal, summary: .concise),
            metadata: ["trace_id": "trace_123"]
        ))

        let object = try requestObject(from: transport)
        #expect(object["instructions"] as? String == "Be precise.")
        #expect(object["previous_response_id"] as? String == "resp_prev")
        #expect(object["conversation"] as? String == "conv_123")
        #expect(object["max_output_tokens"] as? Int == 128)
        #expect(object["parallel_tool_calls"] as? Bool == true)
        #expect(object["max_tool_calls"] as? Int == 2)
        #expect(object["temperature"] as? Double == 0.25)
        #expect(object["top_p"] as? Double == 0.9)
        #expect(object["store"] as? Bool == false)
        #expect(object["truncation"] as? String == "auto")
        let reasoning = try #require(object["reasoning"] as? [String: Any])
        #expect(reasoning["effort"] as? String == "minimal")
        #expect(reasoning["summary"] as? String == "concise")
        #expect(object["metadata"] as? [String: String] == ["trace_id": "trace_123"])
        #expect(object["tools"] == nil)
    }

    @Test
    func responsesCreateEncodesInclude() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            include: [
                .fileSearchCallResults,
                "future_include.value",
            ]
        ))

        let object = try requestObject(from: transport)
        #expect(object["include"] as? [String] == [
            "file_search_call.results",
            "future_include.value",
        ])
    }

    @Test
    func functionToolSchemaEncodesWithIntegerFidelity() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let schema: OpenAIJSONSchema = [
            "type": .string("object"),
            "properties": .object([
                "count": .object([
                    "type": .string("integer"),
                    "minimum": .integer(1),
                    "multipleOf": .number(0.5),
                ]),
            ]),
            "required": .array([.string("count")]),
            "additionalProperties": .bool(false),
        ]
        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            tools: [.function(OpenAIResponseFunctionTool(
                name: "count_items",
                parameters: schema,
                description: "Count items."
            ))]
        ))

        let object = try requestObject(from: transport)
        let tools = try #require(object["tools"] as? [[String: Any]])
        let tool = try #require(tools.first)
        #expect(tool["type"] as? String == "function")
        #expect(tool["name"] as? String == "count_items")
        #expect(tool["description"] as? String == "Count items.")
        #expect(tool["strict"] as? Bool == true)
        let parameters = try #require(tool["parameters"] as? [String: Any])
        let properties = try #require(parameters["properties"] as? [String: Any])
        let count = try #require(properties["count"] as? [String: Any])
        #expect(count["minimum"] as? Int == 1)
        #expect(count["multipleOf"] as? Double == 0.5)
    }

    @Test
    func toolChoiceEncodesScalarAndFunctionForms() throws {
        #expect(try encodedJSONObject(["tool_choice": OpenAIResponseToolChoice.auto])["tool_choice"] as? String == "auto")
        #expect(try encodedJSONObject(["tool_choice": OpenAIResponseToolChoice.none])["tool_choice"] as? String == "none")
        #expect(try encodedJSONObject(["tool_choice": OpenAIResponseToolChoice.required])["tool_choice"] as? String == "required")

        let object = try encodedJSONObject(["tool_choice": OpenAIResponseToolChoice.function(name: "lookup")])
        let choice = try #require(object["tool_choice"] as? [String: Any])
        #expect(choice["type"] as? String == "function")
        #expect(choice["name"] as? String == "lookup")
        #expect(choice["function"] == nil)
    }

    @Test
    func fileSearchToolEncodesFullShape() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            tools: [.fileSearch(OpenAIResponseFileSearchTool(
                vectorStoreIDs: ["vs_123"],
                filters: .comparison(OpenAIFileSearchComparisonFilter(
                    type: .eq,
                    key: "topic",
                    value: .string("swift")
                )),
                maxNumResults: 12,
                rankingOptions: OpenAIResponseFileSearchRankingOptions(
                    ranker: .default2024_11_15,
                    scoreThreshold: 0.42,
                    hybridSearch: OpenAIResponseFileSearchHybridSearch(
                        embeddingWeight: 0.7,
                        textWeight: 0.3
                    )
                )
            ))]
        ))

        let object = try requestObject(from: transport)
        let tools = try #require(object["tools"] as? [[String: Any]])
        let tool = try #require(tools.first)
        #expect(tool["type"] as? String == "file_search")
        #expect(tool["vector_store_ids"] as? [String] == ["vs_123"])
        #expect(tool["max_num_results"] as? Int == 12)
        let filters = try #require(tool["filters"] as? [String: Any])
        #expect(filters["type"] as? String == "eq")
        #expect(filters["key"] as? String == "topic")
        #expect(filters["value"] as? String == "swift")
        let rankingOptions = try #require(tool["ranking_options"] as? [String: Any])
        #expect(rankingOptions["ranker"] as? String == "default-2024-11-15")
        #expect(rankingOptions["score_threshold"] as? Double == 0.42)
        let hybridSearch = try #require(rankingOptions["hybrid_search"] as? [String: Any])
        #expect(hybridSearch["embedding_weight"] as? Double == 0.7)
        #expect(hybridSearch["text_weight"] as? Double == 0.3)
    }

    @Test
    func fileSearchToolOmitsOptionalFieldsWhenNil() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.fileSearch(OpenAIResponseFileSearchTool(
            vectorStoreIDs: ["vs_123"]
        )))

        #expect(object["type"] as? String == "file_search")
        #expect(object["vector_store_ids"] as? [String] == ["vs_123"])
        #expect(object["filters"] == nil)
        #expect(object["max_num_results"] == nil)
        #expect(object["ranking_options"] == nil)
    }

    @Test
    func webSearchToolEncodesDirectly() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.webSearch(OpenAIResponseWebSearchTool(
            searchContextSize: .high,
            userLocation: OpenAIResponseWebSearchUserLocation(
                country: "US",
                city: "San Francisco",
                region: "CA",
                timezone: "America/Los_Angeles"
            ),
            filters: OpenAIResponseWebSearchFilters(allowedDomains: ["example.com"]),
            externalWebAccess: false
        )))

        #expect(object["type"] as? String == "web_search")
        #expect(object["search_context_size"] as? String == "high")
        let location = try #require(object["user_location"] as? [String: Any])
        #expect(location["type"] as? String == "approximate")
        #expect(location["country"] as? String == "US")
        #expect(location["city"] as? String == "San Francisco")
        #expect(location["region"] as? String == "CA")
        #expect(location["timezone"] as? String == "America/Los_Angeles")
        let filters = try #require(object["filters"] as? [String: Any])
        #expect(filters["allowed_domains"] as? [String] == ["example.com"])
        #expect(object["external_web_access"] as? Bool == false)
    }

    @Test
    func webSearchToolOmitsOptionalFieldsWhenNil() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.webSearch(OpenAIResponseWebSearchTool()))

        #expect(object["type"] as? String == "web_search")
        #expect(object["search_context_size"] as? String == "medium")
        #expect(object["user_location"] == nil)
        #expect(object["filters"] == nil)
        #expect(object["external_web_access"] == nil)
    }

    @Test
    func codeInterpreterToolEncodesDefaultAutoContainer() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.codeInterpreter(OpenAIResponseCodeInterpreterTool()))

        #expect(object["type"] as? String == "code_interpreter")
        let container = try #require(object["container"] as? [String: Any])
        #expect(container.keys.sorted() == ["type"])
        #expect(container["type"] as? String == "auto")
    }

    @Test
    func codeInterpreterToolEncodesAutoContainerWithFilesAndMemoryLimit() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.codeInterpreter(OpenAIResponseCodeInterpreterTool(
            container: .auto(fileIDs: ["file_123"], memoryLimit: .fourGB)
        )))

        #expect(object["type"] as? String == "code_interpreter")
        let container = try #require(object["container"] as? [String: Any])
        #expect(container["type"] as? String == "auto")
        #expect(container["file_ids"] as? [String] == ["file_123"])
        #expect(container["memory_limit"] as? String == "4g")
    }

    @Test
    func codeInterpreterToolEncodesExistingContainerID() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.codeInterpreter(OpenAIResponseCodeInterpreterTool(
            container: .id("cntr_123")
        )))

        #expect(object["type"] as? String == "code_interpreter")
        #expect(object["container"] as? String == "cntr_123")
    }

    @Test
    func imageGenerationToolEncodesBareType() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.imageGeneration(OpenAIResponseImageGenerationTool()))

        #expect(object.keys.sorted() == ["type"])
        #expect(object["type"] as? String == "image_generation")
    }

    @Test
    func imageGenerationToolEncodesOptionsWithSnakeCaseKeys() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.imageGeneration(OpenAIResponseImageGenerationTool(
            model: "gpt-image-1",
            action: .edit,
            size: .square,
            quality: .high,
            inputFidelity: .high,
            inputImageMask: OpenAIResponseImageGenerationInputImageMask(
                fileID: "file_mask",
                imageURL: "https://example.com/mask.png"
            ),
            outputFormat: .webp,
            background: .transparent,
            moderation: .low,
            outputCompression: 80,
            partialImages: 3
        )))

        #expect(object["type"] as? String == "image_generation")
        #expect(object["model"] as? String == "gpt-image-1")
        #expect(object["action"] as? String == "edit")
        #expect(object["size"] as? String == "1024x1024")
        #expect(object["quality"] as? String == "high")
        #expect(object["input_fidelity"] as? String == "high")
        let mask = try #require(object["input_image_mask"] as? [String: Any])
        #expect(mask["file_id"] as? String == "file_mask")
        #expect(mask["image_url"] as? String == "https://example.com/mask.png")
        #expect(object["output_format"] as? String == "webp")
        #expect(object["background"] as? String == "transparent")
        #expect(object["moderation"] as? String == "low")
        #expect(object["output_compression"] as? Int == 80)
        #expect(object["partial_images"] as? Int == 3)
    }

    @Test
    func mcpToolEncodesMinimalFields() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            requireApproval: nil
        )))

        #expect(object.keys.sorted() == ["server_label", "type"])
        #expect(object["type"] as? String == "mcp")
        #expect(object["server_label"] as? String == "deepwiki")
    }

    @Test
    func mcpToolEncodesServerURLEndpoint() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            endpoint: .serverURL("https://mcp.example.com")
        )))

        #expect(object["server_url"] as? String == "https://mcp.example.com")
        #expect(object["connector_id"] == nil)
    }

    @Test
    func mcpToolEncodesConnectorEndpoint() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            endpoint: .connectorID("conn_123")
        )))

        #expect(object["connector_id"] as? String == "conn_123")
        #expect(object["server_url"] == nil)
    }

    @Test
    func mcpToolEncodesAuthorizationAndHeaders() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            authorization: "Bearer token",
            headers: ["X-Workspace": "openai-agents"]
        )))

        #expect(object["authorization"] as? String == "Bearer token")
        #expect(object["headers"] as? [String: String] == ["X-Workspace": "openai-agents"])
    }

    @Test
    func mcpToolEncodesAllowedTools() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            allowedTools: .names(["search", "read"])
        )))

        let allowedTools = try #require(object["allowed_tools"] as? [String: Any])
        #expect(allowedTools["tool_names"] as? [String] == ["search", "read"])
    }

    @Test(arguments: [
        (OpenAIResponseMCPRequireApproval.never, "never"),
        (OpenAIResponseMCPRequireApproval.always, "always"),
    ])
    func mcpToolEncodesScalarRequireApproval(
        requireApproval: OpenAIResponseMCPRequireApproval,
        expected: String
    ) throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            requireApproval: requireApproval
        )))

        #expect(object["require_approval"] as? String == expected)
    }

    @Test
    func mcpToolEncodesFilterRequireApproval() throws {
        let object = try encodedJSONObject(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(
            serverLabel: "deepwiki",
            requireApproval: .filter(always: ["write"], never: ["read"])
        )))

        let requireApproval = try #require(object["require_approval"] as? [String: Any])
        let always = try #require(requireApproval["always"] as? [String: Any])
        let never = try #require(requireApproval["never"] as? [String: Any])
        #expect(always["tool_names"] as? [String] == ["write"])
        #expect(never["tool_names"] as? [String] == ["read"])
    }

    @Test
    func fileSearchRankerEncodesSupportedConstants() throws {
        #expect(try encodedJSONObject(["ranker": OpenAIResponseFileSearchRanker.auto])["ranker"] as? String == "auto")
        #expect(
            try encodedJSONObject(["ranker": OpenAIResponseFileSearchRanker.default2024_11_15])["ranker"] as? String
                == "default-2024-11-15"
        )
    }

    @Test
    func hostedFileSearchToolChoiceEncodesObjectForm() throws {
        let object = try encodedJSONObject(OpenAIResponseToolChoice.hosted(type: .fileSearch))

        #expect(object.keys.sorted() == ["type"])
        #expect(object["type"] as? String == "file_search")
    }

    @Test
    func hostedCodeInterpreterToolChoiceEncodesObjectForm() throws {
        let object = try encodedJSONObject(OpenAIResponseToolChoice.hosted(type: .codeInterpreter))

        #expect(object.keys.sorted() == ["type"])
        #expect(object["type"] as? String == "code_interpreter")
    }

    @Test
    func hostedImageGenerationToolChoiceEncodesObjectForm() throws {
        let object = try encodedJSONObject(OpenAIResponseToolChoice.hosted(type: .imageGeneration))

        #expect(object.keys.sorted() == ["type"])
        #expect(object["type"] as? String == "image_generation")
    }

    @Test
    func mcpToolChoiceEncodesServerLabelOnlyObjectForm() throws {
        let object = try encodedJSONObject(OpenAIResponseToolChoice.mcp(serverLabel: "deepwiki"))

        #expect(object.keys.sorted() == ["server_label", "type"])
        #expect(object["type"] as? String == "mcp")
        #expect(object["server_label"] as? String == "deepwiki")
        #expect(object["name"] == nil)
    }

    @Test
    func mcpToolChoiceEncodesServerLabelAndNameObjectForm() throws {
        let object = try encodedJSONObject(OpenAIResponseToolChoice.mcp(
            serverLabel: "deepwiki",
            name: "search"
        ))

        #expect(object.keys.sorted() == ["name", "server_label", "type"])
        #expect(object["type"] as? String == "mcp")
        #expect(object["server_label"] as? String == "deepwiki")
        #expect(object["name"] as? String == "search")
    }

    @Test
    func emptyToolsOmitByDefault() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            tools: []
        ))

        let object = try requestObject(from: transport)
        #expect(object["tools"] == nil)
    }

    @Test
    func emptyToolsCanBeIncludedWhenRequested() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            tools: [],
            includeEmptyTools: true
        ))

        let object = try requestObject(from: transport)
        let tools = try #require(object["tools"] as? [Any])
        #expect(tools.isEmpty)
    }

    @Test
    func promptOwnedHostedToolChoicePreservesObjectChoiceWithoutLocalTools() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            prompt: OpenAIResponsePrompt(id: "pmpt_123"),
            toolChoice: .hosted(type: .fileSearch)
        ))

        let object = try requestObject(from: transport)
        let toolChoice = try #require(object["tool_choice"] as? [String: Any])
        #expect(toolChoice["type"] as? String == "file_search")
    }

    @Test
    func promptOwnedScalarToolChoiceIsPreserved() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            prompt: OpenAIResponsePrompt(id: "pmpt_123"),
            toolChoice: .required
        ))

        let object = try requestObject(from: transport)
        #expect(object["tool_choice"] as? String == "required")
    }

    @Test
    func promptOwnedHostedToolChoiceIsPreservedWithLocalTools() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            input: "Hello",
            prompt: OpenAIResponsePrompt(id: "pmpt_123"),
            tools: [.fileSearch(OpenAIResponseFileSearchTool(vectorStoreIDs: ["vs_123"]))],
            toolChoice: .hosted(type: .fileSearch)
        ))

        let object = try requestObject(from: transport)
        let toolChoice = try #require(object["tool_choice"] as? [String: Any])
        #expect(toolChoice["type"] as? String == "file_search")
    }

    @Test
    func fileSearchFilterAliasesEncodeComparisonAndCompoundFilters() throws {
        let comparison = try encodedJSONObject(OpenAIFileSearchFilter.comparison(OpenAIFileSearchComparisonFilter(
            type: .gte,
            key: "year",
            value: .integer(2024)
        )))
        #expect(comparison["type"] as? String == "gte")
        #expect(comparison["key"] as? String == "year")
        #expect(comparison["value"] as? Int == 2024)

        let compound = try encodedJSONObject(OpenAIFileSearchFilter.compound(OpenAIFileSearchCompoundFilter(
            type: .and,
            filters: [
                .comparison(OpenAIFileSearchComparisonFilter(type: .eq, key: "kind", value: .string("doc"))),
                .comparison(OpenAIFileSearchComparisonFilter(type: .lt, key: "rank", value: .integer(10))),
            ]
        )))
        #expect(compound["type"] as? String == "and")
        let filters = try #require(compound["filters"] as? [[String: Any]])
        #expect(filters.count == 2)
        #expect(filters[0]["type"] as? String == "eq")
        #expect(filters[1]["type"] as? String == "lt")
    }

    @Test
    func structuredOutputJSONSchemaEncodesDescriptionAndStrict() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            text: OpenAIResponseTextConfig(
                format: .jsonSchema(
                    name: "Answer",
                    schema: ["type": .string("object"), "required": .array([.string("answer")])],
                    description: "Answer schema.",
                    strict: true
                ),
                verbosity: .low
            )
        ))

        let object = try requestObject(from: transport)
        let text = try #require(object["text"] as? [String: Any])
        #expect(text["verbosity"] as? String == "low")
        let format = try #require(text["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["name"] as? String == "Answer")
        #expect(format["description"] as? String == "Answer schema.")
        #expect(format["strict"] as? Bool == true)
        let schema = try #require(format["schema"] as? [String: Any])
        #expect(schema["type"] as? String == "object")
    }

    @Test
    func functionCallOutputInputItemEncodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: .items([
                .message(OpenAIResponseInputMessage(role: "user", content: "Continue")),
                .functionCallOutput(OpenAIResponseFunctionCallOutputInputItem(
                    callID: "call_123",
                    output: #"{"ok":true}"#
                )),
            ])
        ))

        let object = try requestObject(from: transport)
        let input = try #require(object["input"] as? [[String: Any]])
        #expect(input[0]["role"] as? String == "user")
        #expect(input[1]["type"] as? String == "function_call_output")
        #expect(input[1]["call_id"] as? String == "call_123")
        #expect(input[1]["output"] as? String == #"{"ok":true}"#)
    }

    @Test
    func functionCallInputItemEncodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: .items([
                .message(OpenAIResponseInputMessage(role: "user", content: "Weather?")),
                .functionCall(OpenAIResponseFunctionCallInputItem(
                    callID: "call_123",
                    name: "get_weather",
                    arguments: #"{"city":"Sydney"}"#
                )),
                .functionCallOutput(OpenAIResponseFunctionCallOutputInputItem(
                    callID: "call_123",
                    output: "sunny"
                )),
            ])
        ))

        let object = try requestObject(from: transport)
        let input = try #require(object["input"] as? [[String: Any]])
        #expect(input[1]["type"] as? String == "function_call")
        #expect(input[1]["call_id"] as? String == "call_123")
        #expect(input[1]["name"] as? String == "get_weather")
        #expect(input[1]["arguments"] as? String == #"{"city":"Sydney"}"#)
        #expect(input[2]["type"] as? String == "function_call_output")
    }

    @Test
    func mcpApprovalResponseInputItemEncodesApproveWithoutReason() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: .items([
                .mcpApprovalResponse(OpenAIResponseMCPApprovalResponseInputItem(
                    approvalRequestID: "mcp_approval_123",
                    approve: true
                )),
            ])
        ))

        let object = try requestObject(from: transport)
        let input = try #require(object["input"] as? [[String: Any]])
        #expect(input[0]["type"] as? String == "mcp_approval_response")
        #expect(input[0]["approval_request_id"] as? String == "mcp_approval_123")
        #expect(input[0]["approve"] as? Bool == true)
        #expect(input[0]["reason"] == nil)
        #expect(input[0]["id"] == nil)
    }

    @Test
    func mcpApprovalResponseInputItemEncodesRejectWithReason() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: .items([
                .mcpApprovalResponse(OpenAIResponseMCPApprovalResponseInputItem(
                    approvalRequestID: "mcp_approval_456",
                    approve: false,
                    reason: "Needs a narrower query."
                )),
            ])
        ))

        let object = try requestObject(from: transport)
        let input = try #require(object["input"] as? [[String: Any]])
        #expect(input[0]["type"] as? String == "mcp_approval_response")
        #expect(input[0]["approval_request_id"] as? String == "mcp_approval_456")
        #expect(input[0]["approve"] as? Bool == false)
        #expect(input[0]["reason"] as? String == "Needs a narrower query.")
        #expect(input[0]["id"] == nil)
    }

    @Test
    func responsesCreateStreamingPreservesFullCreateRequestAndAddsStream() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.completed","response":{"id":"resp_123"}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await collect(client.responses.createStreaming(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: "Hello",
            previousResponseID: "resp_prev",
            conversation: "conv_123",
            tools: [.function(OpenAIResponseFunctionTool(
                name: "lookup",
                parameters: ["type": .string("object")]
            ))],
            text: OpenAIResponseTextConfig(format: .jsonObject)
        )))

        let object = try requestObject(from: transport)
        #expect(object["model"] as? String == "gpt-4.1-mini")
        #expect(object["input"] as? String == "Hello")
        #expect(object["previous_response_id"] as? String == "resp_prev")
        #expect(object["conversation"] as? String == "conv_123")
        #expect(object["stream"] as? Bool == true)
        #expect((object["tools"] as? [[String: Any]])?.first?["name"] as? String == "lookup")
        let text = try #require(object["text"] as? [String: Any])
        #expect((text["format"] as? [String: Any])?["type"] as? String == "json_object")
    }

    @Test
    func responsesCreateStreamingDecodesFakeTransportChunksAndSkipsDone() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"ignored"}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        #expect(events.map(\.delta) == ["Hel"])
        #expect(events.first?.sequenceNumber == 1)
        #expect(events.first?.rawJSON == Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8))
    }

    @Test
    func responseStreamEventDecodedDirectlyHasNoRawJSON() throws {
        let event = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)
        )

        #expect(event.type == "response.output_text.delta")
        #expect(event.delta == "Hel")
        #expect(event.rawJSON == nil)
    }

    @Test
    func streamFunctionCallArgumentsDeltaAndDoneDecode() throws {
        let delta = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.function_call_arguments.delta","delta":"{\"city\"","sequence_number":1}"#.utf8)
        )

        #expect(delta.type == "response.function_call_arguments.delta")
        #expect(delta.delta == #"{"city""#)
        #expect(delta.arguments == nil)
        #expect(delta.name == nil)

        let done = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.function_call_arguments.done","arguments":"{\"city\":\"Sydney\"}","name":"lookup_weather","sequence_number":2}"#.utf8)
        )

        #expect(done.type == "response.function_call_arguments.done")
        #expect(done.delta == nil)
        #expect(done.arguments == #"{"city":"Sydney"}"#)
        #expect(done.name == "lookup_weather")
    }

    @Test
    func streamOutputItemDonePreservesFunctionCallItem() throws {
        let raw = """
        {
          "type": "response.output_item.done",
          "sequence_number": 3,
          "item": {
            "id": "fc_123",
            "type": "function_call",
            "call_id": "call_123",
            "name": "lookup_weather",
            "arguments": "{\\"city\\":\\"Sydney\\"}",
            "status": "completed",
            "namespace": "weather"
          }
        }
        """

        let event = try JSONDecoder().decode(OpenAIResponseStreamEvent.self, from: Data(raw.utf8))

        #expect(event.type == "response.output_item.done")
        #expect(event.sequenceNumber == 3)
        let item = try #require(event.item)
        #expect(item.id == "fc_123")
        #expect(item.type == "function_call")
        #expect(item.callID == "call_123")
        #expect(item.name == "lookup_weather")
        #expect(item.arguments == #"{"city":"Sydney"}"#)
        #expect(item.status == "completed")
        #expect(item.namespace == "weather")
    }

    @Test
    func streamingOutputItemAddedPreservesItemPayload() async throws {
        let raw = #"{"type":"response.output_item.added","sequence_number":2,"item":{"id":"fc_123","type":"function_call","call_id":"call_123","name":"lookup_weather","arguments":"{}","status":"in_progress","namespace":"weather"}}"#
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [OpenAIStreamChunk(data: Data(raw.utf8))])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        let event = try #require(events.first)
        #expect(event.rawJSON == Data(raw.utf8))
        #expect(event.item?.id == "fc_123")
        #expect(event.item?.type == "function_call")
        #expect(event.item?.callID == "call_123")
        #expect(event.item?.name == "lookup_weather")
        #expect(event.item?.arguments == "{}")
        #expect(event.item?.status == "in_progress")
        #expect(event.item?.namespace == "weather")
    }

    @Test
    func responseCompletedStreamEventWithFunctionCallPreservesRawJSON() async throws {
        let raw = #"{"type":"response.completed","response":{"id":"resp_123","output":[{"type":"function_call","call_id":"call_123","name":"lookup","arguments":"{}"}]}}"#
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [OpenAIStreamChunk(data: Data(raw.utf8))])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.createStreaming(
            OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
        ))

        let event = try #require(events.first)
        #expect(event.rawJSON == Data(raw.utf8))
        #expect(event.response?.functionCalls.first?.callID == "call_123")
    }

    @Test
    func streamFileSearchCallLifecycleEventsDecode() throws {
        let searching = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.file_search_call.searching","sequence_number":1,"item_id":"fs_123","output_index":0}"#.utf8)
        )
        #expect(searching.type == "response.file_search_call.searching")
        #expect(searching.itemID == "fs_123")
        #expect(searching.outputIndex == 0)

        let completed = try JSONDecoder().decode(
            OpenAIResponseStreamEvent.self,
            from: Data(#"{"type":"response.file_search_call.completed","sequence_number":2,"item_id":"fs_123","output_index":0}"#.utf8)
        )
        #expect(completed.type == "response.file_search_call.completed")
        #expect(completed.itemID == "fs_123")
        #expect(completed.outputIndex == 0)
    }

    @Test
    func streamOutputItemDonePreservesFileSearchCallItem() throws {
        let raw = """
        {
          "type": "response.output_item.done",
          "sequence_number": 3,
          "item": {
            "id": "fs_123",
            "type": "file_search_call",
            "status": "completed",
            "queries": ["swift concurrency"],
            "results": [
              {
                "file_id": "file_123",
                "filename": "guide.md",
                "score": 0.99,
                "text": "Use actors.",
                "attributes": { "category": "docs" }
              }
            ]
          }
        }
        """

        let event = try JSONDecoder().decode(OpenAIResponseStreamEvent.self, from: Data(raw.utf8))

        let item = try #require(event.item)
        #expect(item.id == "fs_123")
        #expect(item.type == "file_search_call")
        #expect(item.status == "completed")
        #expect(item.queries == ["swift concurrency"])
        #expect(item.results?.first?.fileID == "file_123")
        #expect(item.results?.first?.filename == "guide.md")
    }

    @Test
    func streamOutputTextAnnotationAddedDecodesAnnotationAndIndex() throws {
        let raw = """
        {
          "type": "response.output_text.annotation.added",
          "sequence_number": 4,
          "item_id": "msg_123",
          "output_index": 0,
          "content_index": 0,
          "annotation_index": 1,
          "annotation": {
            "type": "file_citation",
            "file_id": "file_123",
            "filename": "guide.md",
            "index": 8
          }
        }
        """

        let event = try JSONDecoder().decode(OpenAIResponseStreamEvent.self, from: Data(raw.utf8))

        #expect(event.type == "response.output_text.annotation.added")
        #expect(event.annotationIndex == 1)
        #expect(event.annotation?.type == "file_citation")
        #expect(event.annotation?.fileID == "file_123")
        #expect(event.annotation?.filename == "guide.md")
        #expect(event.annotation?.index == 8)
    }

    @Test
    func responsesCreateStreamingThrowsPublicStreamErrorForErrorEvent() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"error","error":{"message":"bad stream","type":"server_error","param":null,"code":"x"}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected stream error")
        } catch let error as OpenAIResponseStreamError {
            #expect(error.event.type == "error")
            #expect(error.error?.message == "bad stream")
            #expect(error.message == "bad stream")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateStreamingThrowsPublicStreamErrorForTopLevelErrorPayload() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"error":{"message":"bad top","type":"server_error","param":null,"code":null}}"#.utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected stream error")
        } catch let error as OpenAIResponseStreamError {
            #expect(error.event.type == "error")
            #expect(error.error?.message == "bad top")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateStreamingThrowsMalformedJSON() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data("{".utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected decoding error")
        } catch is DecodingError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesGetSendsGETToResponseIDWithNilBodyAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse(id: "resp_get"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.get("resp_get")

        #expect(response.id == "resp_get")
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_get")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesGetEncodesGoCompatibleQueryParameters() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.get("resp_123", query: OpenAIResponseGetRequest(
            include: [
                .fileSearchCallResults,
                .webSearchCallActionSources,
                "future_include.value",
            ],
            includeObfuscation: false,
            startingAfter: 9_223_372_036_854_775_807
        ))

        let request = try #require(transport.requests.first)
        let url = request.url.absoluteString
        #expect(url.hasPrefix("https://api.openai.com/v1/responses/resp_123?"))
        #expect(url.contains("include%5B%5D=file_search_call.results"))
        #expect(url.contains("include%5B%5D=web_search_call.action.sources"))
        #expect(url.contains("include%5B%5D=future_include.value"))
        #expect(url.contains("include_obfuscation=false"))
        #expect(url.contains("starting_after=9223372036854775807"))
    }

    @Test
    func responsesGetEscapesResponseIDAsSinglePathSegment() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)
        let ids = ["resp/with/slash", "resp with space", "resp?query", "resp%percent"]

        for id in ids {
            transport.enqueueResponse(successResponse(id: id))
            _ = try await client.responses.get(id)
        }

        #expect(transport.requests.map(\.url.absoluteString) == [
            "https://api.openai.com/v1/responses/resp%2Fwith%2Fslash",
            "https://api.openai.com/v1/responses/resp%20with%20space",
            "https://api.openai.com/v1/responses/resp%3Fquery",
            "https://api.openai.com/v1/responses/resp%25percent",
        ])
    }

    @Test
    func responsesGetStreamingSendsGETQueryEventStreamHeadersAndDecodesEvents() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueStream(chunks: [
            OpenAIStreamChunk(data: Data(#"{"type":"response.output_text.delta","delta":"Hel","sequence_number":1}"#.utf8)),
            OpenAIStreamChunk(data: Data("[DONE]".utf8)),
        ])
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let events = try await collect(client.responses.getStreaming(
            "resp_123",
            query: OpenAIResponseGetRequest(include: [.messageOutputTextLogprobs], includeObfuscation: true)
        ))

        #expect(events.map(\.delta) == ["Hel"])
        let request = try #require(transport.requests.first)
        #expect(request.method == "GET")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "text/event-stream")
        #expect(request.headers["Content-Type"] == nil)
        let url = request.url.absoluteString
        #expect(url.hasPrefix("https://api.openai.com/v1/responses/resp_123?"))
        #expect(url.contains("include%5B%5D=message.output_text.logprobs"))
        #expect(url.contains("include_obfuscation=true"))
        #expect(url.contains("stream=true"))
    }

    @Test
    func responsesCancelSendsPOSTToCancelWithNilBodyAndDecodes() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse(id: "resp_cancelled"))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.cancel("resp_cancelled")

        #expect(response.id == "resp_cancelled")
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_cancelled/cancel")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesDeleteSendsDELETEWithNilBodyAndWildcardAccept() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(statusCode: 204, headers: [:], body: Data()))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        try await client.responses.delete("resp_delete")

        let request = try #require(transport.requests.first)
        #expect(request.method == "DELETE")
        #expect(request.url.absoluteString == "https://api.openai.com/v1/responses/resp_delete")
        #expect(request.body == nil)
        #expect(request.headers["Accept"] == "*/*")
        #expect(request.headers["Content-Type"] == nil)
    }

    @Test
    func responsesLifecycleEmptyResponseIDFailsBeforeTransport() async throws {
        let transport = FakeOpenAITransport()
        let client = OpenAIClient(apiKey: "key", transport: transport)

        await expectMissingResponseID {
            _ = try await client.responses.get("")
        }
        await expectMissingResponseID {
            _ = try await client.responses.cancel("")
        }
        await expectMissingResponseID {
            try await client.responses.delete("")
        }
        await expectMissingResponseID {
            _ = try await collect(client.responses.getStreaming(""))
        }

        #expect(transport.requests.isEmpty)
    }

    @Test
    func responsesCreateStreamingPropagatesStreamingStatusError() async throws {
        let response = OpenAIHTTPResponse(
            statusCode: 429,
            headers: ["X-Request-ID": "req_stream"],
            body: Data(#"{"error":{"message":"rate limited","type":"rate_limit_error","param":null,"code":null}}"#.utf8)
        )
        let transport = FakeOpenAITransport()
        transport.enqueueStreamError(OpenAIAPIStatusError.make(from: response))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await collect(client.responses.createStreaming(
                OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello")
            ))
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 429)
            #expect(error.requestID == "req_stream")
            #expect(error.error?.message == "rate limited")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreateEncodesMessageArrayInput() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: [
                OpenAIResponseInputMessage(role: "system", content: "Be concise."),
                OpenAIResponseInputMessage(role: "user", content: "Hello"),
            ]
        ))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let input = try #require(object?["input"] as? [[String: Any]])
        #expect(input.count == 2)
        #expect(input[0]["role"] as? String == "system")
        #expect(input[0]["content"] as? String == "Be concise.")
        #expect(input[1]["role"] as? String == "user")
        #expect(input[1]["content"] as? String == "Hello")
    }

    @Test
    func responsesCreateEncodesContentListInputText() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: [
                OpenAIResponseInputMessage(role: "user", content: [
                    .inputText("Describe this."),
                ]),
            ]
        ))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let input = try #require(object?["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        #expect(content.count == 1)
        #expect(content[0]["type"] as? String == "input_text")
        #expect(content[0]["text"] as? String == "Describe this.")
    }

    @Test
    func responsesCreateEncodesMixedContentListInputInOrder() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: [
                OpenAIResponseInputMessage(role: "user", content: [
                    .inputText("Use these."),
                    .inputImage(OpenAIResponseInputImageContent(
                        imageURL: "https://example.com/image.png",
                        fileID: "file_image",
                        detail: "high"
                    )),
                    .inputFile(OpenAIResponseInputFileContent(
                        fileID: "file_doc",
                        fileData: "data:application/pdf;base64,abc",
                        fileURL: "https://example.com/file.pdf",
                        filename: "file.pdf",
                        detail: "low"
                    )),
                ]),
            ]
        ))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let input = try #require(object?["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        #expect(content.count == 3)
        #expect(content[0]["type"] as? String == "input_text")
        #expect(content[0]["text"] as? String == "Use these.")
        #expect(content[1]["type"] as? String == "input_image")
        #expect(content[1]["image_url"] as? String == "https://example.com/image.png")
        #expect(content[1]["file_id"] as? String == "file_image")
        #expect(content[1]["detail"] as? String == "high")
        #expect(content[2]["type"] as? String == "input_file")
        #expect(content[2]["file_id"] as? String == "file_doc")
        #expect(content[2]["file_data"] as? String == "data:application/pdf;base64,abc")
        #expect(content[2]["file_url"] as? String == "https://example.com/file.pdf")
        #expect(content[2]["filename"] as? String == "file.pdf")
        #expect(content[2]["detail"] as? String == "low")
    }

    @Test
    func responsesCreateOmitsNilContentFields() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(successResponse())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        _ = try await client.responses.create(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: [
                OpenAIResponseInputMessage(role: "user", content: [
                    .inputImage(OpenAIResponseInputImageContent(imageURL: "https://example.com/image.png")),
                    .inputFile(OpenAIResponseInputFileContent(fileID: "file_doc")),
                ]),
            ]
        ))

        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let input = try #require(object?["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        #expect(content[0]["image_url"] as? String == "https://example.com/image.png")
        #expect(content[0]["file_id"] == nil)
        #expect(content[0]["detail"] == nil)
        #expect(content[1]["file_id"] as? String == "file_doc")
        #expect(content[1]["file_data"] == nil)
        #expect(content[1]["file_url"] == nil)
        #expect(content[1]["filename"] == nil)
    }

    @Test
    func responsesCreateDecodesRealisticFixtureWithExtraFields() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(realisticResponseFixture.utf8)
        ))
        let client = OpenAIClient(apiKey: "key", transport: transport)

        let response = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))

        #expect(response.id == "resp_123")
        #expect(response.object == "response")
        #expect(response.createdAt == 1_713_837_200)
        #expect(response.status == "completed")
        #expect(response.model == "gpt-4.1-mini")
        #expect(response.output?.first?.id == "msg_123")
        #expect(response.output?.first?.type == "message")
        #expect(response.output?.first?.status == "completed")
        #expect(response.output?.first?.role == "assistant")
        #expect(response.outputText == "Hello there.")
        #expect(response.usage == OpenAIResponseUsage(inputTokens: 3, outputTokens: 4, totalTokens: 7))
    }

    @Test
    func outputTextDecodesTopLevelOutputTextAndPrefersIt() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output_text": "Top-level text.",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Nested text." }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == "Top-level text.")
    }

    @Test
    func outputTextFallsBackToJoinedOutputTextPartsInOrder() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "refusal", "text": "ignored" },
                { "type": "output_text", "text": " there" }
              ]
            },
            {
              "content": [
                { "type": "output_text", "text": "." }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == "Hello there.")
    }

    @Test
    func outputTextReturnsNilWhenTopLevelAndNestedOutputTextAreAbsent() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "content": [
                { "type": "refusal", "text": "ignored" },
                { "type": "mystery" }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.outputText == nil)
    }

    @Test
    func responsesWithEquivalentPublicOutputTextCompareEqual() throws {
        let topLevelOutputText = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "output_text": "Hello there.",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "output_text", "text": " there." }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """.utf8))
        let nestedOutputText = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "output": [
            {
              "content": [
                { "type": "output_text", "text": "Hello" },
                { "type": "output_text", "text": " there." }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """.utf8))

        #expect(topLevelOutputText.outputText == nestedOutputText.outputText)
        #expect(topLevelOutputText == nestedOutputText)
    }

    @Test
    func unknownOutputItemsAndRefusalContentDecodeAndAreIgnoredByOutputText() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "type": "unknown_tool_call",
              "unexpected": true
            },
            {
              "type": "message",
              "content": [
                { "type": "refusal", "refusal": "No." },
                { "type": "mystery", "text": "ignored" }
              ]
            }
          ]
        }
        """.utf8))

        #expect(response.output?.count == 2)
        #expect(response.outputText == nil)
    }

    @Test
    func functionCallOutputItemDecodesAndConvenienceFiltersCompleteCalls() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "fc_123",
              "type": "function_call",
              "call_id": "call_123",
              "name": "lookup_weather",
              "arguments": "{\\"city\\":\\"Sydney\\"}",
              "status": "completed"
            },
            {
              "type": "function_call",
              "call_id": "call_incomplete",
              "arguments": "{}"
            }
          ]
        }
        """.utf8))

        let item = try #require(response.output?.first)
        #expect(item.type == "function_call")
        #expect(item.callID == "call_123")
        #expect(item.name == "lookup_weather")
        #expect(item.arguments == #"{"city":"Sydney"}"#)
        #expect(response.functionCalls.count == 1)
        #expect(response.functionCalls.first?.id == "fc_123")
    }

    @Test
    func fileSearchCallOutputItemDecodesAndConvenienceFiltersCalls() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "fs_123",
              "type": "file_search_call",
              "status": "completed",
              "queries": ["swift responses", "file search"],
              "results": [
                {
                  "attributes": {
                    "topic": "swift",
                    "score_bucket": 2,
                    "public": true
                  },
                  "file_id": "file_123",
                  "filename": "responses.md",
                  "score": 0.87,
                  "text": "Responses file search."
                }
              ]
            },
            { "type": "message" }
          ]
        }
        """.utf8))

        let call = try #require(response.fileSearchCalls.first)
        #expect(call.id == "fs_123")
        #expect(call.queries == ["swift responses", "file search"])
        #expect(call.status == "completed")
        let result = try #require(call.results?.first)
        #expect(result.fileID == "file_123")
        #expect(result.filename == "responses.md")
        #expect(result.score == 0.87)
        #expect(result.text == "Responses file search.")
        #expect(result.attributes?["topic"] == .string("swift"))
        #expect(result.attributes?["score_bucket"] == .integer(2))
        #expect(result.attributes?["public"] == .bool(true))
        #expect(response.fileSearchCalls.count == 1)
    }

    @Test
    func imageGenerationCallOutputItemDecodesResult() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "ig_123",
              "type": "image_generation_call",
              "status": "completed",
              "result": "base64-result"
            }
          ]
        }
        """.utf8))

        let item = try #require(response.output?.first)
        #expect(item.id == "ig_123")
        #expect(item.type == "image_generation_call")
        #expect(item.status == "completed")
        #expect(item.result == "base64-result")
        #expect(item.output == nil)
    }

    @Test
    func mcpCallOutputItemDecodesOutput() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "mcp_123",
              "type": "mcp_call",
              "status": "completed",
              "server_label": "deepwiki",
              "name": "search",
              "arguments": "{\\"query\\":\\"agents\\"}",
              "output": "metadata",
              "error": "tool failed"
            }
          ]
        }
        """.utf8))

        let item = try #require(response.output?.first)
        #expect(item.id == "mcp_123")
        #expect(item.type == "mcp_call")
        #expect(item.status == "completed")
        #expect(item.serverLabel == "deepwiki")
        #expect(item.name == "search")
        #expect(item.arguments == #"{"query":"agents"}"#)
        #expect(item.output == "metadata")
        #expect(item.error == "tool failed")
        #expect(item.result == nil)
    }

    @Test
    func mcpListToolsOutputItemDecodesMetadata() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "mcp_list_123",
              "type": "mcp_list_tools",
              "status": "completed",
              "server_label": "deepwiki",
              "output": "tools"
            }
          ]
        }
        """.utf8))

        let item = try #require(response.output?.first)
        #expect(item.id == "mcp_list_123")
        #expect(item.type == "mcp_list_tools")
        #expect(item.status == "completed")
        #expect(item.serverLabel == "deepwiki")
        #expect(item.output == "tools")
    }

    @Test
    func mcpApprovalRequestOutputItemDecodesMetadata() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "id": "mcp_approval_123",
              "type": "mcp_approval_request",
              "status": "in_progress",
              "approval_request_id": "approval_123",
              "server_label": "deepwiki",
              "name": "write_file",
              "arguments": "{\\"path\\":\\"README.md\\"}"
            }
          ]
        }
        """.utf8))

        let item = try #require(response.output?.first)
        #expect(item.id == "mcp_approval_123")
        #expect(item.type == "mcp_approval_request")
        #expect(item.status == "in_progress")
        #expect(item.approvalRequestID == "approval_123")
        #expect(item.serverLabel == "deepwiki")
        #expect(item.name == "write_file")
        #expect(item.arguments == #"{"path":"README.md"}"#)
    }

    @Test
    func outputTextDecodesFileSearchAnnotations() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "type": "message",
              "content": [
                {
                  "type": "output_text",
                  "text": "See cited sources.",
                  "annotations": [
                    {
                      "type": "file_citation",
                      "file_id": "file_123",
                      "filename": "source.md",
                      "index": 4
                    },
                    {
                      "type": "url_citation",
                      "start_index": 0,
                      "end_index": 3,
                      "title": "Docs",
                      "url": "https://example.com/docs"
                    },
                    {
                      "type": "container_file_citation",
                      "container_id": "cntr_123",
                      "file_id": "file_456",
                      "filename": "container.txt"
                    },
                    {
                      "type": "file_path",
                      "file_id": "file_789",
                      "filename": "path.txt",
                      "index": 9
                    }
                  ]
                }
              ]
            }
          ]
        }
        """.utf8))

        let annotations = try #require(response.output?.first?.content?.first?.annotations)
        #expect(annotations.count == 4)
        #expect(annotations[0].type == "file_citation")
        #expect(annotations[0].fileID == "file_123")
        #expect(annotations[0].filename == "source.md")
        #expect(annotations[0].index == 4)
        #expect(annotations[1].type == "url_citation")
        #expect(annotations[1].startIndex == 0)
        #expect(annotations[1].endIndex == 3)
        #expect(annotations[1].title == "Docs")
        #expect(annotations[1].url == "https://example.com/docs")
        #expect(annotations[2].type == "container_file_citation")
        #expect(annotations[2].containerID == "cntr_123")
        #expect(annotations[2].fileID == "file_456")
        #expect(annotations[3].type == "file_path")
        #expect(annotations[3].fileID == "file_789")
        #expect(annotations[3].filename == "path.txt")
    }

    @Test
    func reasoningSummaryItemDecodesWithoutFailing() throws {
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: Data("""
        {
          "id": "resp_123",
          "output": [
            {
              "type": "reasoning",
              "summary": [
                { "type": "summary_text", "text": "Checked available data." }
              ],
              "encrypted_content": "ignored"
            }
          ]
        }
        """.utf8))

        #expect(response.output?.first?.type == "reasoning")
        #expect(response.output?.first?.summary?.first?.text == "Checked available data.")
        #expect(response.outputText == nil)
    }

    @Test
    func responsesCreatePropagatesStatusErrorsWithRequestID() async throws {
        let body = Data(#"{"error":{"message":"bad request","type":"invalid_request_error","param":"input","code":"bad_input"}}"#.utf8)
        let response = OpenAIHTTPResponse(
            statusCode: 400,
            headers: ["X-Request-ID": "req_123"],
            body: body
        )
        let transport = FakeOpenAITransport()
        transport.enqueueResponse(response)
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
            Issue.record("Expected status error")
        } catch let error as OpenAIAPIStatusError {
            #expect(error.statusCode == 400)
            #expect(error.response == response)
            #expect(error.requestID == "req_123")
            #expect(error.error == OpenAIError(
                message: "bad request",
                type: "invalid_request_error",
                param: "input",
                code: "bad_input"
            ))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func responsesCreatePropagatesTransportErrors() async throws {
        let transport = FakeOpenAITransport()
        transport.enqueueError(CancellationError())
        let client = OpenAIClient(apiKey: "key", transport: transport)

        do {
            _ = try await client.responses.create(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
            Issue.record("Expected transport error")
        } catch is CancellationError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func openAIJSONValueRoundTripsDecodedJSONValues() throws {
        let raw = #"{"integer":1,"double":1.5,"object":{"nested":"value"},"array":[1,true,null],"bool":true,"null":null}"#
        let decoded = try JSONDecoder().decode([String: OpenAIJSONValue].self, from: Data(raw.utf8))

        #expect(decoded["integer"] == .integer(1))
        #expect(decoded["double"] == .number(1.5))
        #expect(decoded["object"] == .object(["nested": .string("value")]))
        #expect(decoded["array"] == .array([.integer(1), .bool(true), .null]))
        #expect(decoded["bool"] == .bool(true))
        #expect(decoded["null"] == .null)

        let encoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONDecoder().decode([String: OpenAIJSONValue].self, from: encoded)

        #expect(roundTripped == decoded)
    }

    @Test
    func responseTypesAreSendable() {
        assertSendable(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: "Hello"))
        assertSendable(OpenAIResponseCreateRequest(model: "gpt-4.1-mini", input: [
            OpenAIResponseInputMessage(role: "user", content: "Hello"),
        ]))
        assertSendable(OpenAIResponseCreateRequest(
            model: "gpt-4.1-mini",
            input: .items([.functionCallOutput(OpenAIResponseFunctionCallOutputInputItem(callID: "call_123", output: "{}"))]),
            tools: [.function(OpenAIResponseFunctionTool(name: "lookup", parameters: ["type": .string("object")]))],
            toolChoice: .function(name: "lookup"),
            text: OpenAIResponseTextConfig(format: .jsonSchema(name: "Result", schema: ["type": .string("object")]))
        ))
        assertSendable(OpenAIResponseInput.text("Hello"))
        assertSendable(OpenAIResponseInput.messages([OpenAIResponseInputMessage(role: "user", content: "Hello")]))
        assertSendable(OpenAIResponseInput.items([
            .message(OpenAIResponseInputMessage(role: "user", content: "Hello")),
            .functionCallOutput(OpenAIResponseFunctionCallOutputInputItem(callID: "call_123", output: "{}")),
        ]))
        assertSendable(OpenAIJSONValue.integer(1))
        assertSendable(OpenAIResponseTool.function(OpenAIResponseFunctionTool(name: "lookup", parameters: [:])))
        assertSendable(OpenAIResponseTool.fileSearch(OpenAIResponseFileSearchTool(vectorStoreIDs: ["vs_123"])))
        assertSendable(OpenAIResponseTool.webSearch(OpenAIResponseWebSearchTool()))
        assertSendable(OpenAIResponseTool.codeInterpreter(OpenAIResponseCodeInterpreterTool()))
        assertSendable(OpenAIResponseTool.mcp(OpenAIResponseMCPTool(serverLabel: "deepwiki")))
        assertSendable(OpenAIResponseMCPToolEndpoint.connectorID("conn_123"))
        assertSendable(OpenAIResponseMCPAllowedTools.names(["search"]))
        assertSendable(OpenAIResponseMCPRequireApproval.filter(always: ["write"], never: ["read"]))
        assertSendable(OpenAIResponseFileSearchTool(
            vectorStoreIDs: ["vs_123"],
            filters: .comparison(OpenAIFileSearchComparisonFilter(type: .eq, key: "topic", value: .string("swift"))),
            maxNumResults: 5,
            rankingOptions: OpenAIResponseFileSearchRankingOptions(
                ranker: .auto,
                scoreThreshold: 0.5,
                hybridSearch: OpenAIResponseFileSearchHybridSearch(embeddingWeight: 0.8, textWeight: 0.2)
            )
        ))
        assertSendable(OpenAIResponseFileSearchRankingOptions(ranker: .default2024_11_15))
        assertSendable(OpenAIResponseFileSearchHybridSearch(embeddingWeight: 0.8, textWeight: 0.2))
        assertSendable(OpenAIResponseFileSearchRanker.auto)
        assertSendable(OpenAIResponseCodeInterpreterTool(container: .auto(fileIDs: ["file_123"], memoryLimit: .fourGB)))
        assertSendable(OpenAIResponseCodeInterpreterContainer.id("cntr_123"))
        assertSendable(OpenAIResponseCodeInterpreterMemoryLimit.sixteenGB)
        assertSendable(OpenAIResponseToolChoice.auto)
        assertSendable(OpenAIResponseToolChoice.hosted(type: .fileSearch))
        assertSendable(OpenAIResponseToolChoice.hosted(type: .codeInterpreter))
        assertSendable(OpenAIResponseHostedToolChoiceType.fileSearch)
        assertSendable(OpenAIResponseHostedToolChoiceType.codeInterpreter)
        assertSendable(OpenAIResponseTextConfig(format: .jsonObject, verbosity: .medium))
        assertSendable(OpenAIResponseInputMessage(role: "user", content: "Hello"))
        assertSendable(OpenAIResponseGetRequest(
            include: [.reasoningEncryptedContent],
            includeObfuscation: true,
            startingAfter: 0
        ))
        assertSendable(OpenAIResponseIncludable.codeInterpreterCallOutputs)
        assertSendable(OpenAIResponseError.missingResponseID)
        assertSendable(try! JSONDecoder().decode(OpenAIResponse.self, from: Data(#"{"id":"resp_123"}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseUsage.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseOutputItem.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseFileSearchResult.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseContent.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseTextAnnotation.self, from: Data(#"{}"#.utf8)))
        assertSendable(try! JSONDecoder().decode(OpenAIResponseReasoningSummaryPart.self, from: Data(#"{}"#.utf8)))
    }

    private func assertSendable<T: Sendable>(_ value: T) {
        _ = value
    }

    private func collect(
        _ stream: AsyncThrowingStream<OpenAIResponseStreamEvent, Error>
    ) async throws -> [OpenAIResponseStreamEvent] {
        var events: [OpenAIResponseStreamEvent] = []
        for try await event in stream {
            events.append(event)
        }
        return events
    }

    private func expectMissingResponseID(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected missing response ID")
        } catch OpenAIResponseError.missingResponseID {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    private func successResponse(id: String = "resp_123") -> OpenAIHTTPResponse {
        OpenAIHTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"{"id":"\#(id)","status":"completed"}"#.utf8)
        )
    }

    private func requestObject(from transport: FakeOpenAITransport) throws -> [String: Any] {
        let request = try #require(transport.requests.first)
        let body = try #require(request.body)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func encodedJSONObject<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private var realisticResponseFixture: String {
        """
        {
          "id": "resp_123",
          "object": "response",
          "created_at": 1713837200,
          "status": "completed",
          "model": "gpt-4.1-mini",
          "parallel_tool_calls": true,
          "output": [
            {
              "id": "msg_123",
              "type": "message",
              "status": "completed",
              "role": "assistant",
              "unrelated": { "ignored": true },
              "content": [
                {
                  "type": "output_text",
                  "text": "Hello there.",
                  "annotations": []
                }
              ]
            }
          ],
          "usage": { "input_tokens": 3, "output_tokens": 4, "total_tokens": 7 }
        }
        """
    }
}
