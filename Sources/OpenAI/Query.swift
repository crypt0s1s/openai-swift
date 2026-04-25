import Foundation

internal func openAIPath(_ path: String, queryItems: [URLQueryItem]) -> String {
    guard !queryItems.isEmpty else {
        return path
    }

    let query = queryItems
        .map { item in
            let name = percentEncodeQueryComponent(item.name)
            guard let value = item.value else {
                return name
            }

            return name + "=" + percentEncodeQueryComponent(value)
        }
        .joined(separator: "&")

    guard !query.isEmpty else {
        return path
    }

    return path + (path.contains("?") ? "&" : "?") + query
}

private func percentEncodeQueryComponent(_ value: String) -> String {
    var output = ""

    for byte in value.utf8 {
        if isUnreservedQueryByte(byte) {
            output.append(Character(UnicodeScalar(byte)))
        } else {
            output.append("%")
            output.append(hexDigit(byte >> 4))
            output.append(hexDigit(byte & 0x0F))
        }
    }

    return output
}

private func isUnreservedQueryByte(_ byte: UInt8) -> Bool {
    switch byte {
    case 65...90, 97...122, 48...57, 45, 46, 95, 126:
        return true
    default:
        return false
    }
}

private func hexDigit(_ value: UInt8) -> Character {
    Character(UnicodeScalar(value < 10 ? value + 48 : value + 55))
}
