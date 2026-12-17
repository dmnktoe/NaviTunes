import Foundation
import yl33lyMusicCore
import Testing

@Suite("Account list")
struct AccountListTests {
    private static func account(_ host: String, _ user: String = "anna") -> Account {
        Account(baseURL: URL(string: "https://\(host)") ?? URL(filePath: "/"), username: user)
    }

    private let home = Self.account("music.example.com")
    private let office = Self.account("office.example.com")
    private let cabin = Self.account("cabin.example.com")

    private static func encode(_ value: some Encodable) -> Data? {
        try? JSONEncoder().encode(value)
    }

    // MARK: - Migration

    @Test("Nothing stored: no accounts, none active")
    func empty() {
        let list = AccountList.decode(list: nil, active: nil, legacy: nil)
        #expect(list.accounts.isEmpty)
        #expect(list.active == nil)
    }

    @Test("The single account of older versions becomes the list and the active account")
    func migratesLegacyAccount() {
        let list = AccountList.decode(list: nil, active: nil, legacy: Self.encode(home))
        #expect(list.accounts == [home])
        #expect(list.active == home)
    }

    @Test("A stored list keeps its order and its active account")
    func readsStoredList() {
        let list = AccountList.decode(
            list: Self.encode([home, office, cabin]), active: Self.encode(office), legacy: Self.encode(office)
        )
        #expect(list.accounts == [home, office, cabin])
        #expect(list.active == office)
    }

    @Test("An account an older version signed in to is added and becomes active")
    func addsUnknownLegacyAccount() {
        let list = AccountList.decode(list: Self.encode([home]), active: Self.encode(home), legacy: Self.encode(office))
        #expect(list.accounts == [home, office])
        #expect(list.active == office)
    }

    @Test("Without a stored active account, the legacy one or the first one is active")
    func fallsBackForActive() {
        let withLegacy = AccountList.decode(list: Self.encode([home, office]), active: nil, legacy: Self.encode(office))
        #expect(withLegacy.active == office)
        let withoutLegacy = AccountList.decode(list: Self.encode([home, office]), active: nil, legacy: nil)
        #expect(withoutLegacy.active == home)
    }

    @Test("Unreadable data is ignored instead of losing the legacy account")
    func ignoresDamagedData() {
        let list = AccountList.decode(list: Data("nonsense".utf8), active: Data([0xFF]), legacy: Self.encode(home))
        #expect(list.accounts == [home])
        #expect(list.active == home)
    }

    @Test("Encoding and decoding gives the same list back")
    func roundTrip() {
        var list = AccountList()
        list.add(home)
        list.add(office)
        list.activate(home)
        let stored = list.encoded()
        let decoded = AccountList.decode(list: stored.list, active: stored.active, legacy: stored.active)
        #expect(decoded == list)
    }

    @Test("Names survive encoding and decoding")
    func roundTripNames() {
        var list = AccountList()
        list.add(home)
        list.rename(home, to: "Living Room")
        let stored = list.encoded()
        let decoded = AccountList.decode(list: stored.list, active: stored.active, legacy: nil, names: stored.names)
        #expect(decoded.title(for: home) == "Living Room")
    }

    @Test("A name replaces the host; an empty name brings the host back")
    func rename() {
        var list = AccountList()
        list.add(home)
        list.rename(home, to: "  Living Room ")
        #expect(list.title(for: home) == "Living Room")
        list.rename(home, to: " ")
        #expect(list.title(for: home) == "music.example.com")
    }

    @Test("Removing an account forgets its name")
    func removeForgetsName() {
        var list = AccountList()
        list.add(home)
        list.rename(home, to: "Living Room")
        list.remove(home)
        list.add(home)
        #expect(list.title(for: home) == "music.example.com")
    }

    @Test("An empty list stores nothing")
    func encodesEmptyList() {
        let stored = AccountList().encoded()
        #expect(stored.list == nil)
        #expect(stored.active == nil)
    }

    @Test("The active account is stored in the format of the single account of older versions")
    func activeMatchesLegacyFormat() throws {
        var list = AccountList()
        list.add(home)
        let data = try #require(list.encoded().active)
        let decoded = try JSONDecoder().decode(Account.self, from: data)
        #expect(decoded == home)
    }

    // MARK: - Changes

    @Test("Adding appends and activates; adding again keeps the place")
    func add() {
        var list = AccountList()
        list.add(home)
        list.add(office)
        #expect(list.accounts == [home, office])
        #expect(list.active == office)
        list.add(home)
        #expect(list.accounts == [home, office])
        #expect(list.active == home)
    }

    @Test("Duplicates passed to the initializer are dropped, an unknown active account falls back to the first")
    func initializer() {
        let list = AccountList(accounts: [home, office, home], active: cabin)
        #expect(list.accounts == [home, office])
        #expect(list.active == home)
    }

    @Test("Activating an unknown account changes nothing")
    func activateUnknown() {
        var list = AccountList(accounts: [home, office], active: office)
        list.activate(cabin)
        #expect(list.active == office)
        list.activate(home)
        #expect(list.active == home)
    }

    @Test("Same server, other user: a different account")
    func distinguishesUsers() {
        let other = Self.account("music.example.com", "ben")
        var list = AccountList()
        list.add(home)
        list.add(other)
        #expect(list.accounts.count == 2)
    }

    // MARK: - Removing

    @Test("Removing the active account activates the one after it")
    func removeActiveMiddle() {
        var list = AccountList(accounts: [home, office, cabin], active: office)
        list.remove(office)
        #expect(list.accounts == [home, cabin])
        #expect(list.active == cabin)
    }

    @Test("Removing the active last account activates the one before it")
    func removeActiveLast() {
        var list = AccountList(accounts: [home, office, cabin], active: cabin)
        list.remove(cabin)
        #expect(list.active == office)
    }

    @Test("Removing another account keeps the active one")
    func removeInactive() {
        var list = AccountList(accounts: [home, office, cabin], active: cabin)
        list.remove(home)
        #expect(list.accounts == [office, cabin])
        #expect(list.active == cabin)
    }

    @Test("Removing the only account leaves none active")
    func removeOnly() {
        var list = AccountList(accounts: [home], active: home)
        list.remove(home)
        #expect(list.accounts.isEmpty)
        #expect(list.active == nil)
    }

    @Test("Removing an unknown account changes nothing")
    func removeUnknown() {
        var list = AccountList(accounts: [home, office], active: home)
        list.remove(cabin)
        #expect(list.accounts == [home, office])
        #expect(list.active == home)
    }

    // MARK: - Titles

    @Test("Titles show the host, with the user when another account shares it")
    func titles() {
        let other = Self.account("music.example.com", "ben")
        let list = AccountList(accounts: [home, office, other], active: home)
        #expect(list.title(for: office) == "office.example.com")
        #expect(list.title(for: home) == "anna@music.example.com")
        #expect(list.title(for: other) == "ben@music.example.com")
    }
}

