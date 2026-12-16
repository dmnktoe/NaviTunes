import CryptoKit
import Foundation

/// Parameter list of a request. The order is kept and keys may repeat
/// (for example `songId` when creating a playlist).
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

    /// Encoding for `application/x-www-form-urlencoded` and for query strings.
    /// Deliberately strict: `+`, `&`, `=` and `;` are encoded as well.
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
    /// Subsonic token: `md5(password + salt)` as a hex string.
    static func token(password: String, salt: String) -> String {
        Insecure.MD5.hash(data: Data((password + salt).utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func makeSalt() -> String {
        (0..<6).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }
}
