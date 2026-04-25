import Foundation

public protocol OpenAIIdentifiablePageItem: Sendable {
    var id: String { get }
}

public struct OpenAIPage<Item: Decodable & Sendable>: Decodable, Sendable {
    public let object: String?
    public let data: [Item]

    public init(object: String? = nil, data: [Item]) {
        self.object = object
        self.data = data
    }
}

extension OpenAIPage: Equatable where Item: Equatable {}

public struct OpenAICursorPage<Item: Decodable & Sendable>: Decodable, Sendable {
    public let object: String?
    public let data: [Item]
    public let firstID: String?
    public let lastID: String?
    public let hasMore: Bool?

    public init(object: String? = nil, data: [Item], firstID: String? = nil, lastID: String? = nil, hasMore: Bool? = nil) {
        self.object = object
        self.data = data
        self.firstID = firstID
        self.lastID = lastID
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case object
        case data
        case firstID = "first_id"
        case lastID = "last_id"
        case hasMore = "has_more"
    }
}

extension OpenAICursorPage: Equatable where Item: Equatable {}

public struct OpenAIListOrder: RawRepresentable, Codable, Sendable, Equatable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public static let asc = OpenAIListOrder(rawValue: "asc")
    public static let desc = OpenAIListOrder(rawValue: "desc")
}

public struct OpenAICursorPageSequence<Item: Decodable & OpenAIIdentifiablePageItem & Sendable>: AsyncSequence, Sendable {
    public typealias Element = Item

    private let pages: OpenAICursorPageLoader<Item>

    public init(
        initialCursor: String? = nil,
        loader: @escaping @Sendable (String?) async throws -> OpenAICursorPage<Item>
    ) {
        self.pages = OpenAICursorPageLoader(initialCursor: initialCursor, loader: loader)
    }

    public func makeAsyncIterator() -> Iterator {
        Iterator(pageIterator: pages.makeAsyncIterator())
    }

    public struct Iterator: AsyncIteratorProtocol {
        private var pageIterator: OpenAICursorPageLoader<Item>.Iterator
        private var items: [Item] = []
        private var index = 0

        fileprivate init(pageIterator: OpenAICursorPageLoader<Item>.Iterator) {
            self.pageIterator = pageIterator
        }

        public mutating func next() async throws -> Item? {
            while index >= items.count {
                guard let page = try await pageIterator.next() else {
                    return nil
                }

                items = page.data
                index = 0
            }

            let item = items[index]
            index += 1
            return item
        }
    }
}

internal struct OpenAICursorPageLoader<Item: Decodable & OpenAIIdentifiablePageItem & Sendable>: AsyncSequence, Sendable {
    internal typealias Element = OpenAICursorPage<Item>

    private let initialCursor: String?
    private let loader: @Sendable (String?) async throws -> OpenAICursorPage<Item>

    internal init(
        initialCursor: String? = nil,
        loader: @escaping @Sendable (String?) async throws -> OpenAICursorPage<Item>
    ) {
        self.initialCursor = initialCursor
        self.loader = loader
    }

    internal func makeAsyncIterator() -> Iterator {
        Iterator(nextCursor: initialCursor, loader: loader)
    }

    internal struct Iterator: AsyncIteratorProtocol {
        private var nextCursor: String?
        private var shouldLoad = true
        private let loader: @Sendable (String?) async throws -> OpenAICursorPage<Item>

        fileprivate init(
            nextCursor: String?,
            loader: @escaping @Sendable (String?) async throws -> OpenAICursorPage<Item>
        ) {
            self.nextCursor = nextCursor
            self.loader = loader
        }

        internal mutating func next() async throws -> OpenAICursorPage<Item>? {
            guard shouldLoad else {
                return nil
            }

            let page = try await loader(nextCursor)
            let cursor = page.lastID ?? page.data.last?.id

            if page.hasMore == false || page.data.isEmpty || cursor == nil {
                shouldLoad = false
            } else {
                nextCursor = cursor
            }

            return page
        }
    }
}
