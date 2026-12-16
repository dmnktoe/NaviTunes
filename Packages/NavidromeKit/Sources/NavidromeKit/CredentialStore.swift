import Foundation
import Security
import Synchronization

/// Wozu ein gespeichertes Passwort gehört: ein Benutzer auf einem Server.
public struct CredentialKey: Sendable, Hashable {
    public var baseURL: URL
    public var username: String

    public init(baseURL: URL, username: String) {
        self.baseURL = baseURL
        self.username = username
    }

    var account: String { "\(username)@\(baseURL.absoluteString)" }
}

/// Bewahrt Passwörter auf. Die App benutzt den Schlüsselbund, Tests einen Speicher im Arbeitsspeicher.
public protocol CredentialStore: Sendable {
    /// Das gespeicherte Passwort, oder `nil`, wenn keines hinterlegt ist.
    func password(for key: CredentialKey) throws -> String?
    /// Speichert das Passwort und ersetzt ein vorhandenes.
    func setPassword(_ password: String, for key: CredentialKey) throws
    /// Löscht das Passwort. Kein Fehler, wenn keines hinterlegt war.
    func removePassword(for key: CredentialKey) throws
}

public enum CredentialStoreError: Error, Sendable, Hashable, LocalizedError {
    /// Der Zugriff wurde verweigert oder der Schlüsselbund ist gesperrt.
    case accessDenied
    /// Der Eintrag enthält keinen lesbaren Text.
    case invalidData
    case unexpected(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .accessDenied: "Der Zugriff auf den Schlüsselbund wurde nicht erlaubt."
        case .invalidData: "Der Eintrag im Schlüsselbund ist nicht lesbar."
        case .unexpected(let status): "Der Schlüsselbund meldet einen Fehler (\(status))."
        }
    }
}

/// Passwörter im Anmelde-Schlüsselbund des Benutzers, ein Eintrag je Server und Benutzer.
public struct KeychainCredentialStore: CredentialStore {
    /// Unter diesem Namen erscheinen die Einträge in der Schlüsselbundverwaltung.
    public let service: String

    public init(service: String) {
        self.service = service
    }

    private func query(for key: CredentialKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.account,
        ]
    }

    public func password(for key: CredentialKey) throws -> String? {
        var query = query(for: key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
                throw CredentialStoreError.invalidData
            }
            return password
        case errSecItemNotFound:
            return nil
        default:
            throw Self.error(for: status)
        }
    }

    public func setPassword(_ password: String, for key: CredentialKey) throws {
        // Erst löschen, dann neu anlegen: Ändern würde Zugriff auf den alten Eintrag verlangen
        // und nach jedem neuen Build der App nachfragen.
        try removePassword(for: key)

        var attributes = query(for: key)
        attributes[kSecValueData] = Data(password.utf8)
        attributes[kSecAttrLabel] = "NaviTunes (\(key.baseURL.host() ?? key.baseURL.absoluteString))"
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw Self.error(for: status) }
    }

    public func removePassword(for key: CredentialKey) throws {
        let status = SecItemDelete(query(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error(for: status) }
    }

    private static func error(for status: OSStatus) -> CredentialStoreError {
        switch status {
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed: .accessDenied
        default: .unexpected(status: status)
        }
    }
}

/// Speicher im Arbeitsspeicher, für Tests und Vorschauen.
public final class InMemoryCredentialStore: CredentialStore {
    private let passwords = Mutex<[CredentialKey: String]>([:])

    public init() {}

    public func password(for key: CredentialKey) -> String? {
        passwords.withLock { $0[key] }
    }

    public func setPassword(_ password: String, for key: CredentialKey) {
        passwords.withLock { $0[key] = password }
    }

    public func removePassword(for key: CredentialKey) {
        passwords.withLock { $0[key] = nil }
    }
}
