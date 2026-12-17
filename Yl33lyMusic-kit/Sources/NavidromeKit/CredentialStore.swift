import Foundation
import Security
import Synchronization

public struct CredentialKey: Sendable, Hashable {
    public var baseURL: URL
    public var username: String

    public init(baseURL: URL, username: String) {
        self.baseURL = baseURL
        self.username = username
    }

    var account: String { "\(username)@\(baseURL.absoluteString)" }
}

public protocol CredentialStore: Sendable {
    func password(for key: CredentialKey) throws -> String?
    func setPassword(_ password: String, for key: CredentialKey) throws
    func removePassword(for key: CredentialKey) throws
}

public enum CredentialStoreError: Error, Sendable, Hashable, LocalizedError {
    case accessDenied
    case invalidData
    case unexpected(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .accessDenied: String(localized: "Access to the keychain was not allowed.", bundle: .module)
        case .invalidData: String(localized: "The keychain item cannot be read.", bundle: .module)
        case .unexpected(let status): String(localized: "The keychain reported an error (\(Int(status))).", bundle: .module)
        }
    }
}

public struct KeychainCredentialStore: CredentialStore {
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
        try removePassword(for: key)

        var attributes = query(for: key)
        attributes[kSecValueData] = Data(password.utf8)
        attributes[kSecAttrLabel] = "yl33ly Music (\(key.baseURL.host() ?? key.baseURL.absoluteString))"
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

