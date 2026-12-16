import Foundation

// MARK: - Antwort-Umschlag

/// `{"subsonic-response": {...}}`
struct ResponseEnvelope<Payload: Decodable>: Decodable {
    let response: ResponseBody<Payload>

    private enum CodingKeys: String, CodingKey {
        case response = "subsonic-response"
    }
}

/// Inhalt von `subsonic-response`. Die eigentlichen Daten liegen unter einem Schlüssel,
/// der vom Endpunkt abhängt (`album`, `searchResult3`, …) und über `userInfo` hereingereicht wird.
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

/// Platzhalter für Endpunkte ohne Daten (`ping`, `star`, …).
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

// MARK: - Nachsichtiges Dekodieren

/// Navidrome schickt für „kein Wert“ je nach Feld gar nichts, `""`, `0` oder `{}`.
/// Diese Helfer bringen das auf einheitliche Optionals.
extension KeyedDecodingContainer where Key == AnyKey {
    /// Fehlend oder leer wird zu `nil`.
    func string(_ key: Key) throws -> String? {
        guard let value = try decodeIfPresent(String.self, forKey: key), !value.isEmpty else { return nil }
        return value
    }

    /// Akzeptiert Zeichenkette oder Zahl (IDs sind je nach Server mal das eine, mal das andere).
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

    /// Fehlend oder `0` wird zu `nil` (Jahr, Bewertung, BPM, Bittiefe …).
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

    /// Fehlende Listen sind leere Listen.
    func array<Element: Decodable>(_ key: Key, of type: Element.Type = Element.self) throws -> [Element] {
        try decodeIfPresent([Element].self, forKey: key) ?? []
    }
}

// MARK: - Datum

enum SubsonicDate {
    /// Liest ISO-8601-Zeitstempel mit beliebig vielen Nachkommastellen und `Z` oder `±hh:mm`.
    static func parse(_ text: String) -> Date? {
        var text = text
        var fraction: TimeInterval = 0

        // Nachkommastellen herauslösen: Go schreibt zwischen 1 und 9 Stellen.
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
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Kein gültiges Datum: \(text)")
            }
            return date
        }
        return decoder
    }
}
