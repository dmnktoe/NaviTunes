import Foundation
import Testing
@testable import NavidromeKit

@Suite("Password storage")
struct CredentialStoreTests {
    private let key = CredentialKey(baseURL: URL(string: "https://music.example.com")!, username: "anna")
    private let other = CredentialKey(baseURL: URL(string: "https://music.example.com")!, username: "bert")

    private func roundTrip(_ store: some CredentialStore) throws {
        #expect(try store.password(for: key) == nil)

        try store.setPassword("first", for: key)
        #expect(try store.password(for: key) == "first")
        #expect(try store.password(for: other) == nil, "Different user, different item")

        try store.setPassword("second with ümlaut, é & symbols", for: key)
        #expect(try store.password(for: key) == "second with ümlaut, é & symbols")

        try store.removePassword(for: key)
        #expect(try store.password(for: key) == nil)
        try store.removePassword(for: key)  // deleting twice is not an error
    }

    @Test("In-memory store")
    func inMemory() throws {
        try roundTrip(InMemoryCredentialStore())
    }

    /// Writes a throwaway item under its own service name into the keychain and deletes it again.
    @Test("Keychain: store, replace, delete")
    func keychain() throws {
        let store = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        defer { try? store.removePassword(for: key) }
        try roundTrip(store)
    }

    @Test("Two services share no items")
    func separateServices() throws {
        let first = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        let second = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        defer { try? first.removePassword(for: key) }
        try first.setPassword("only here", for: key)
        #expect(try second.password(for: key) == nil)
    }
}
