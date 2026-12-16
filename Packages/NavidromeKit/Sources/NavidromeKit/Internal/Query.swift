import CryptoKit
import Foundation

/// Parameterliste einer Anfrage. Die Reihenfolge bleibt erhalten, Schlüssel dürfen mehrfach vorkommen
/// (z. B. `songId` beim Anlegen einer Wiedergabeliste).
struct Query: Sendable {
    private(set) var items: [URLQueryItem] = []

    init() {}

    mutating func add(_ name: String, _ value: String?) {
        guard let value else { return }
        items.append(URLQueryItem(name: name, value: value))
    }

    mutating func add(_ name: String, _ value: Int?) {
        add(name, value.map(String.init))
    }

    mutating func add(_ name: String, _ value: Bool?) {
        add(name, value.map { $0 ? "true" : "false" })
    }

    mutating func add(_ name: String, _ values: [String]) {
        for value in values { add(name, value) }
    }

    mutating func add(_ name: String, _ values: [Int]) {
        for value in values { add(name, value) }
    }

    /// Kodierung für `application/x-www-form-urlencoded` und für Query-Strings.
    /// Bewusst streng: auch `+`, `&`, `=` und `;` werden kodiert.
    static func formEncoded(_ items: [URLQueryItem]) -> String {
        items
            .map { "\(escape($0.name))=\(escape($0.value ?? ""))" }
            .joined(separator: "&")
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func escape(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: unreserved) ?? string
    }
}

enum Authentication {
    /// Subsonic-Token: `md5(passwort + salt)` als Hex-String.
    static func token(password: String, salt: String) -> String {
        Insecure.MD5.hash(data: Data((password + salt).utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func makeSalt() -> String {
        (0..<6).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }
}
