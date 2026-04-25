import Foundation

internal struct OpenAISSEParser: Sendable {
    private var buffer = Data()
    private var event: String?
    private var dataLines: [Data] = []

    internal init() {}

    internal mutating func append(_ data: Data) throws -> [OpenAIStreamChunk] {
        buffer.append(data)
        var chunks: [OpenAIStreamChunk] = []

        while let newlineRange = buffer.firstNewlineRange() {
            let line = buffer.subdata(in: 0..<newlineRange.lowerBound)
            buffer.removeSubrange(0..<newlineRange.upperBound)

            if let chunk = try consumeLine(line) {
                chunks.append(chunk)
            }
        }

        return chunks
    }

    internal mutating func finish() throws -> [OpenAIStreamChunk] {
        if !buffer.isEmpty {
            _ = try consumeLine(buffer)
            buffer.removeAll(keepingCapacity: false)
        }

        guard !dataLines.isEmpty || event != nil else {
            return []
        }

        return [dispatch()]
    }

    private mutating func consumeLine(_ line: Data) throws -> OpenAIStreamChunk? {
        if line.isEmpty {
            guard !dataLines.isEmpty || event != nil else {
                return nil
            }

            return dispatch()
        }

        let field: Data
        let value: Data
        if let colon = line.firstIndex(of: UInt8(ascii: ":")) {
            field = line.subdata(in: line.startIndex..<colon)
            let valueStart = line.index(after: colon)
            var rawValue = line.subdata(in: valueStart..<line.endIndex)
            if rawValue.first == UInt8(ascii: " ") {
                rawValue.removeFirst()
            }
            value = rawValue
        } else {
            field = line
            value = Data()
        }

        switch String(decoding: field, as: UTF8.self) {
        case "":
            return nil
        case "event":
            event = String(decoding: value, as: UTF8.self)
        case "data":
            dataLines.append(value)
        default:
            break
        }

        return nil
    }

    private mutating func dispatch() -> OpenAIStreamChunk {
        let payload = dataLines.joined(separator: UInt8(ascii: "\n"))
        let chunk = OpenAIStreamChunk(event: event, data: payload)
        event = nil
        dataLines.removeAll(keepingCapacity: true)
        return chunk
    }
}

private extension Data {
    func firstNewlineRange() -> Range<Data.Index>? {
        guard let index = firstIndex(where: { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }) else {
            return nil
        }

        if self[index] == UInt8(ascii: "\r") {
            let next = self.index(after: index)
            if next < endIndex, self[next] == UInt8(ascii: "\n") {
                return index..<self.index(after: next)
            }
        }

        return index..<self.index(after: index)
    }

}

private extension Array where Element == Data {
    func joined(separator: UInt8) -> Data {
        var result = Data()
        for (index, line) in enumerated() {
            if index > 0 {
                result.append(separator)
            }
            result.append(line)
        }
        return result
    }
}
