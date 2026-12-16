import Foundation

/// The servers the app knows, in the order they were added, and the one that is open.
///
/// Pure value: `AppModel` keeps it in the settings (`SettingsKey.accounts`, `SettingsKey.activeAccount`).
/// Invariant: `active` is `nil` exactly when the list is empty, otherwise it is one of `accounts`.
public nonisolated struct AccountList: Hashable, Sendable {
    public private(set) var accounts: [Account]
    public private(set) var active: Account?

    /// Duplicates are dropped; an `active` account that isn't listed falls back to the first one.
    public init(accounts: [Account] = [], active: Account? = nil) {
        var unique: [Account] = []
        for account in accounts where !unique.contains(account) {
            unique.append(account)
        }
        self.accounts = unique
        if let active, unique.contains(active) {
            self.active = active
        } else {
            self.active = unique.first
        }
    }

    // MARK: - Storage

    /// Reads the stored list.
    ///
    /// Before there was a list, the app kept a single account (`SettingsKey.account`). That one is taken
    /// over, so updating never loses it. If an older version signed in to a server the list doesn't know
    /// yet, that server is added and becomes the active one, because it is what was used last.
    /// - Parameters:
    ///   - list: the encoded `[Account]`, if any.
    ///   - active: the encoded active `Account`, if any.
    ///   - legacy: the encoded single `Account` of older versions, if any.
    public static func decode(list: Data?, active: Data?, legacy: Data?) -> AccountList {
        let decoder = JSONDecoder()
        var accounts = list.flatMap { try? decoder.decode([Account].self, from: $0) } ?? []
        var activeAccount = active.flatMap { try? decoder.decode(Account.self, from: $0) }
        let legacyAccount = legacy.flatMap { try? decoder.decode(Account.self, from: $0) }
        if let legacyAccount, !accounts.contains(legacyAccount) {
            accounts.append(legacyAccount)
            activeAccount = legacyAccount
        } else if activeAccount == nil {
            activeAccount = legacyAccount
        }
        return AccountList(accounts: accounts, active: activeAccount)
    }

    /// The list and the active account as they are stored; `nil` when there is nothing to store.
    public func encoded() -> (list: Data?, active: Data?) {
        let encoder = JSONEncoder()
        let list = accounts.isEmpty ? nil : try? encoder.encode(accounts)
        let current = active.flatMap { try? encoder.encode($0) }
        return (list, current)
    }

    // MARK: - Changes

    /// Adds an account and makes it the active one. An account that is already listed keeps its place.
    public mutating func add(_ account: Account) {
        if !accounts.contains(account) {
            accounts.append(account)
        }
        active = account
    }

    /// Makes a listed account the active one. Accounts that aren't listed are ignored.
    public mutating func activate(_ account: Account) {
        guard accounts.contains(account) else { return }
        active = account
    }

    /// Removes an account. If it was the active one, the account after it becomes active, or the one
    /// before it if it was the last; without any accounts left, none is active.
    public mutating func remove(_ account: Account) {
        guard let index = accounts.firstIndex(of: account) else { return }
        accounts.remove(at: index)
        guard active == account else { return }
        if accounts.isEmpty {
            active = nil
        } else {
            active = accounts[min(index, accounts.count - 1)]
        }
    }

    // MARK: - Display

    /// Name in menus and lists: the server's host, with the user in front when another account uses the same host.
    public func title(for account: Account) -> String {
        let sharesHost = accounts.contains { $0 != account && $0.displayName == account.displayName }
        return sharesHost ? "\(account.username)@\(account.displayName)" : account.displayName
    }
}
