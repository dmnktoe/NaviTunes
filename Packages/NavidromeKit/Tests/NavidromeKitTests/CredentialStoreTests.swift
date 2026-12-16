import Foundation
import Testing
@testable import NavidromeKit

@Suite("Passwort-Ablage")
struct CredentialStoreTests {
    private let key = CredentialKey(baseURL: URL(string: "https://musik.example.com")!, username: "anna")
    private let other = CredentialKey(baseURL: URL(string: "https://musik.example.com")!, username: "bert")

    private func roundTrip(_ store: some CredentialStore) throws {
        #expect(try store.password(for: key) == nil)

        try store.setPassword("erstes", for: key)
        #expect(try store.password(for: key) == "erstes")
        #expect(try store.password(for: other) == nil, "Anderer Benutzer, anderer Eintrag")

        try store.setPassword("zweites mit Ümlaut & Zeichen", for: key)
        #expect(try store.password(for: key) == "zweites mit Ümlaut & Zeichen")

        try store.removePassword(for: key)
        #expect(try store.password(for: key) == nil)
        try store.removePassword(for: key)  // doppelt löschen ist kein Fehler
    }

    @Test("Speicher im Arbeitsspeicher")
    func inMemory() throws {
        try roundTrip(InMemoryCredentialStore())
    }

    /// Schreibt einen Wegwerf-Eintrag unter eigenem Namen in den Schlüsselbund und löscht ihn wieder.
    @Test("Schlüsselbund: speichern, ersetzen, löschen")
    func keychain() throws {
        let store = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        defer { try? store.removePassword(for: key) }
        try roundTrip(store)
    }

    @Test("Zwei Dienste teilen keine Einträge")
    func separateServices() throws {
        let first = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        let second = KeychainCredentialStore(service: "local.navitunes.tests.\(UUID().uuidString)")
        defer { try? first.removePassword(for: key) }
        try first.setPassword("nur hier", for: key)
        #expect(try second.password(for: key) == nil)
    }
}
