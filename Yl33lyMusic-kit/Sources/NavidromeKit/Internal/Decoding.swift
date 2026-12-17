import Foundation

// MARK: - Response envelope

struct ResponseEnvelope<Payload: Decodable>: Decodable {
    let response: ResponseBody<Payload>

    private enum CodingKeys: String, CodingKey {
        case response = "subsonic-response"
    }
}

struct ResponseBody<Payload: Decodable>: Decodable {
    let info: ServerInfo
    let isOK: Bool
    let error: SubsonicAPIError?
    let payload: Payload?

    init(from decoder: any Decoder) throws {
        info = try ServerInfo(from: decoder)
        let container = try decoder.container(keyedBy: AnyKey.self)
        isOK = try container.decode(String.self, forKey: "status") == "ok"
        error = try container.decodeIfPresent(SubsonicAPIError.self, forKey: "error")
        if isOK, let key = decoder.userInfo[.payloadKey] as? String {
            payload = try container.decodeIfPresent(Payload.self, forKey: AnyKey(key))
        } else {
            payload = nil
        }
    }
}

struct NoPayload: Decodable {}

extension CodingUserInfoKey {
    static let payloadKey = CodingUserInfoKey(rawValue: "NavidromeKit.payloadKey")!
}

struct AnyKey: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ string: String) { stringValue = string }
    init(stringLiteral value: String) { stringValue = value }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

// MARK: - Lenient decoding

extension KeyedDecodingContainer where Key == AnyKey {
    func string(_ key: Key) throws -> String? {
        guard let value = try decodeIfPresent(String.self, forKey: key), !value.isEmpty else { return nil }
        return value
    }

    func identifier(_ key: Key) throws -> String? {
        if let string = try? decodeIfPresent(String.self, forKey: key) {
            return string.isEmpty ? nil : string
        }
        if let number = try? decodeIfPresent(Int.self, forKey: key) {
            return String(number)
        }
        return nil
    }

    func int(_ key: Key) throws -> Int? {
        try decodeIfPresent(Int.self, forKey: key)
    }

    func positiveInt(_ key: Key) throws -> Int? {
        guard let value = try decodeIfPresent(Int.self, forKey: key), value > 0 else { return nil }
        return value
    }

    func bool(_ key: Key) throws -> Bool? {
        try decodeIfPresent(Bool.self, forKey: key)
    }

    func double(_ key: Key) throws -> Double? {
        try decodeIfPresent(Double.self, forKey: key)
    }

    func date(_ key: Key) throws -> Date? {
        guard let text = try string(key) else { return nil }
        return SubsonicDate.parse(text)
    }

    func array<Element: Decodable>(_ key: Key, of type: Element.Type = Element.self) throws -> [Element] {
        try decodeIfPresent([Element].self, forKey: key) ?? []
    }
}

// MARK: - Dates

enum SubsonicDate {
    static func parse(_ text: String) -> Date? {
        var text = text
        var fraction: TimeInterval = 0

        if let dot = text.firstIndex(of: ".") {
            let afterDot = text.index(after: dot)
            let end = text[afterDot...].firstIndex { !$0.isASCII || !$0.isNumber } ?? text.endIndex
            fraction = TimeInterval("0." + text[afterDot..<end]) ?? 0
            text.removeSubrange(dot..<end)
        }

        guard let date = (try? withColon.parse(text)) ?? (try? plain.parse(text)) else { return nil }
        return date.addingTimeInterval(fraction)
    }

    private static let withColon = Date.ISO8601FormatStyle(timeZone: .gmt)
        .year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .colon)
    private static let plain = Date.ISO8601FormatStyle(timeZone: .gmt)
}

extension JSONDecoder {
    static func subsonic(payloadKey: String?) -> JSONDecoder {
        let decoder = JSONDecoder()
        if let payloadKey {
            decoder.userInfo[.payloadKey] = payloadKey
        }
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = SubsonicDate.parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a valid date: \(text)")
            }
            return date
        }
        return decoder
    }
}

