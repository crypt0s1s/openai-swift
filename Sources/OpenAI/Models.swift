import Foundation

public extension OpenAIClient {
    var models: OpenAIModelsEndpoint {
        OpenAIModelsEndpoint(client: self)
    }
}

public struct OpenAIModelsEndpoint: Sendable {
    private let client: OpenAIClient

    internal init(client: OpenAIClient) {
        self.client = client
    }

    public func list() async throws -> OpenAIModelList {
        let response = try await client.send(method: "GET", path: "models")
        return try JSONDecoder().decode(OpenAIModelList.self, from: response.body)
    }

    public func get(_ model: String) async throws -> OpenAIModel {
        guard !model.isEmpty else {
            throw OpenAIModelError.missingModelID
        }

        let response = try await client.send(method: "GET", path: modelPath(model))
        return try JSONDecoder().decode(OpenAIModel.self, from: response.body)
    }

    public func delete(_ model: String) async throws -> OpenAIModelDeleted {
        guard !model.isEmpty else {
            throw OpenAIModelError.missingModelID
        }

        let response = try await client.send(method: "DELETE", path: modelPath(model))
        return try JSONDecoder().decode(OpenAIModelDeleted.self, from: response.body)
    }

    private func modelPath(_ model: String) -> String {
        "models/\(percentEncodedOpenAIPathSegment(model))"
    }
}

public struct OpenAIModelList: Decodable, Sendable, Equatable {
    public let object: String?
    public let data: [OpenAIModel]
}

public struct OpenAIModel: Decodable, Sendable, Equatable {
    public let id: String
    public let created: Int64?
    public let object: String?
    public let ownedBy: String?

    enum CodingKeys: String, CodingKey {
        case id
        case created
        case object
        case ownedBy = "owned_by"
    }
}

public struct OpenAIModelDeleted: Decodable, Sendable, Equatable {
    public let id: String
    public let deleted: Bool
    public let object: String?
}
