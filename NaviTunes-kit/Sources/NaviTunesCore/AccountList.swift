import Foundation

public nonisolated struct AccountList: Hashable, Sendable {
    public private(set) var accounts: [Account]
    public private(set) var active: Account?
    public private(set) var names: [Account: String]

    public init(accounts: [Account] = [], active: Account? = nil, names: [Account: String] = [:]) {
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
        self.names = names.filter { unique.contains($0.key) }
    }

    // MARK: - Storage

    public static func decode(list: Data?, active: Data?, legacy: Data?, names: Data? = nil) -> AccountList {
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
        let stored = names.flatMap { try? decoder.decode([Account: String].self, from: $0) } ?? [:]
        return AccountList(accounts: accounts, active: activeAccount, names: stored)
    }

    public func encoded() -> (list: Data?, active: Data?, names: Data?) {
        let encoder = JSONEncoder()
        let list = accounts.isEmpty ? nil : try? encoder.encode(accounts)
        let current = active.flatMap { try? encoder.encode($0) }
        let stored = names.isEmpty ? nil : try? encoder.encode(names)
        return (list, current, stored)
    }

    // MARK: - Changes

    public mutating func add(_ account: Account) {
        if !accounts.contains(account) {
            accounts.append(account)
        }
        active = account
    }

    public mutating func activate(_ account: Account) {
        guard accounts.contains(account) else { return }
        active = account
    }

    public mutating func remove(_ account: Account) {
        guard let index = accounts.firstIndex(of: account) else { return }
        accounts.remove(at: index)
        names[account] = nil
        guard active == account else { return }
        if accounts.isEmpty {
            active = nil
        } else {
            active = accounts[min(index, accounts.count - 1)]
        }
    }

    public mutating func rename(_ account: Account, to name: String) {
        guard accounts.contains(account) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[account] = trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Display

    public func title(for account: Account) -> String {
        if let name = names[account] { return name }
        let sharesHost = accounts.contains { $0 != account && $0.displayName == account.displayName }
        return sharesHost ? "\(account.username)@\(account.displayName)" : account.displayName
    }
}

