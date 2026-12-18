import Foundation
import LibraryStore
import NavidromeKit
#if os(iOS)
import Network
#endif
import Observation
import OSLog

public nonisolated struct Account: Codable, Hashable, Sendable {
    public var baseURL: URL
    public var username: String

    public init(baseURL: URL, username: String) {
        self.baseURL = baseURL
        self.username = username
    }

    public var displayName: String { baseURL.host() ?? baseURL.absoluteString }

    public var credentialKey: CredentialKey { CredentialKey(baseURL: baseURL, username: username) }

    public var location: LibraryLocation {
        LibraryLocation(configuration: ServerConfiguration(baseURL: baseURL, username: username, password: ""))
    }
}

@Observable
public final class AppModel {
    public struct Session {
        public let account: Account
        public let client: SubsonicClient
        public let library: Library
        public let covers: CoverArtCache
        public let content: LibraryContent
        public let playback: Playback
        public let playlists: PlaylistsModel
        public let radio: RadioPlayer
        public let lyrics: LyricsModel
        public let smartPlaylists: SmartPlaylists
        public let downloads: DownloadsModel

        public var hasPlayer: Bool {
            playback.track != nil || radio.station != nil
        }

        public func endPlayback() {
            radio.stop()
            playback.stop()
        }
    }

    public enum Stage {
        case launching
        case needsSetup
        case ready
    }

    public enum Connection: Equatable {
        case unknown
        case online
        case offline(String)
        case unauthorized

        public var isOffline: Bool {
            if case .offline = self { return true }
            return false
        }
    }

    public enum SignInError: LocalizedError {
        case invalidAddress
        case missingFields

        public var errorDescription: String? {
            switch self {
            case .invalidAddress: String(localized: "This isn’t a valid server address.")
            case .missingFields: String(localized: "Enter a server, username and password.")
            }
        }
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "App")

    public let notices: NoticeCenter

    public private(set) var stage: Stage = .launching
    public private(set) var session: Session?
    public private(set) var connection: Connection = .unknown {
        didSet { announce(connection, after: oldValue) }
    }

    public private(set) var syncProgress: SyncProgress?
    public private(set) var syncError: String?
    public private(set) var lastRefresh: Date?
    public private(set) var launchError: String?
    public private(set) var pendingAccount: Account?

    public private(set) var accountList = AccountList() {
        didSet { storeAccounts() }
    }
    public var accounts: [Account] { accountList.accounts }
    public var activeAccount: Account? { accountList.active }

    public var isSynchronizing: Bool { syncProgress != nil }

    public nonisolated struct CoverPrefetch: Equatable, Sendable {
        public var done: Int
        public var total: Int
    }

    public private(set) var coverPrefetch: CoverPrefetch?
    public private(set) var coverPrefetchNote: String?

    private let credentials: any CredentialStore
    private let defaults: UserDefaults
    private var didStart = false
    private var refreshTask: Task<Void, Never>?
    private var coverPrefetchTask: Task<Void, Never>?
    private var prefetchedRevision: Int?

    public static var defaultCredentials: any CredentialStore {
        if let prefill = AppProfile.prefill {
            return TestCredentialStore(password: prefill.password)
        }
        return KeychainCredentialStore(service: AppProfile.keychainService)
    }

    public init(
        credentials: any CredentialStore = AppModel.defaultCredentials,
        defaults: UserDefaults = AppProfile.defaults,
        notices: NoticeCenter = NoticeCenter()
    ) {
        self.credentials = credentials
        self.defaults = defaults
        self.notices = notices
        defaults.register(defaults: [
            SettingsKey.syncOnActivate: true,
            SettingsKey.coverCacheLimit: SettingsKey.defaultCoverCacheLimit,
            SettingsKey.prefetchCovers: true,
            SettingsKey.backgroundNotifications: true,
            SettingsKey.songNotifications: true,
        ])
        notices.handler = { [weak self] action in self?.handle(action) ?? false }
    }

    // MARK: - Start

    public func start() async {
        guard !didStart else { return }
        didStart = true
        watchNetwork()
        if let profile = AppProfile.name {
            Self.log.info("Profile: \(profile, privacy: .public)")
        }

        loadAccounts()
        guard let account = accountList.active else {
            stage = .needsSetup
            return
        }
        if openStored(account) { refresh() }
    }

    private func loadAccounts() {
        let isFirstLaunchWithList = defaults.object(forKey: SettingsKey.accounts) == nil
        let loaded = AccountList.decode(
            list: defaults.data(forKey: SettingsKey.accounts),
            active: defaults.data(forKey: SettingsKey.activeAccount),
            legacy: defaults.data(forKey: SettingsKey.account),
            names: defaults.data(forKey: SettingsKey.accountNames)
        )
        if isFirstLaunchWithList, let account = loaded.active {
            PlaylistsModel.adoptSharedSelection(forServer: account.location.serverID, defaults: defaults)
        }
        accountList = loaded
    }

    private func storeAccounts() {
        let stored = accountList.encoded()
        defaults.set(stored.list, forKey: SettingsKey.accounts)
        defaults.set(stored.active, forKey: SettingsKey.activeAccount)
        defaults.set(stored.active, forKey: SettingsKey.account)
        defaults.set(stored.names, forKey: SettingsKey.accountNames)
    }

    private func openStored(_ account: Account) -> Bool {
        let password: String?
        do {
            password = try credentials.password(for: account.credentialKey)
        } catch {
            Self.log.error("Keychain not readable: \(String(describing: error), privacy: .public)")
            password = nil
        }
        guard let password else {
            pendingAccount = account
            stage = .needsSetup
            return false
        }
        do {
            install(try makeSession(account, password: password))
        } catch {
            launchError = error.localizedDescription
            pendingAccount = account
            stage = .needsSetup
            return false
        }
        return true
    }

    private func makeSession(_ account: Account, password: String) throws -> Session {
        let configuration = ServerConfiguration(baseURL: account.baseURL, username: account.username, password: password)
        let client = SubsonicClient(configuration: configuration)
        let library = try Library(configuration: configuration)
        let covers = CoverArtCache(client: client, location: library.location)
        let content = LibraryContent(library: library, client: client, notices: notices)
        let playback = Playback(client: client, library: library, content: content, covers: covers, notices: notices)
        let downloads = DownloadsModel(library: library, client: client, content: content, notices: notices)
        let downloadStore = downloads.store
        playback.localFile = { downloadStore.localURL(for: $0) }
        return Session(
            account: account, client: client, library: library, covers: covers, content: content, playback: playback,
            playlists: PlaylistsModel(library: library, client: client, notices: notices),
            radio: RadioPlayer(client: client, playback: playback, notices: notices),
            lyrics: LyricsModel(client: client, playback: playback),
            smartPlaylists: SmartPlaylists(location: library.location, content: content, notices: notices),
            downloads: downloads
        )
    }

    private func install(_ new: Session) {
        session = new
        let content = new.content
        let playback = new.playback
        Task {
            await content.reload()
            playback.restoreQueue()
        }
        connection = .unknown
        syncError = nil
        launchError = nil
        pendingAccount = nil
        lastRefresh = nil
        stage = .ready
        pruneCoverCache()
    }

    private func closeSession() async {
        guard let session else { return }
        session.radio.stop()
        session.playback.shutdown()
        stopCoverPrefetch()
        await stopRefresh()
        await session.downloads.shutdown()
        self.session = nil
        connection = .unknown
        syncError = nil
        notices.dismissAll()
    }

    // MARK: - Signing In and Out

    public func signIn(address: String, username: String, password: String, name: String = "") async throws {
        try await addAccount(address: address, username: username, password: password, name: name)
    }

    public func addAccount(address: String, username: String, password: String, name: String = "") async throws {
        let username = username.trimmingCharacters(in: .whitespaces)
        guard !username.isEmpty, !password.isEmpty else { throw SignInError.missingFields }
        guard let baseURL = ServerConfiguration.normalizedBaseURL(from: address) else { throw SignInError.invalidAddress }

        let account = Account(baseURL: baseURL, username: username)
        let client = SubsonicClient(
            configuration: ServerConfiguration(baseURL: baseURL, username: username, password: password)
        )
        let info = try await client.ping()
        Self.log.info(
            "Signed in: \(info.type ?? "?", privacy: .public) \(info.serverVersion ?? "?", privacy: .public), http=\(baseURL.scheme == "http")"
        )

        let new = try makeSession(account, password: password)
        await closeSession()
        install(new)
        accountList.add(account)
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            accountList.rename(account, to: name)
        }
        store(password, for: account)
        connection = .online
        refresh()
    }

    public func switchTo(_ account: Account) async {
        guard accountList.accounts.contains(account), account != session?.account else { return }
        await closeSession()
        accountList.activate(account)
        Self.log.info("Switched server")
        if openStored(account) { refresh() }
    }

    public func rename(_ account: Account, to name: String) {
        accountList.rename(account, to: name)
    }

    public func updatePassword(_ password: String) async throws {
        guard let account = session?.account else { return }
        try await signIn(address: account.baseURL.absoluteString, username: account.username, password: password)
    }

    private func store(_ password: String, for account: Account) {
        do {
            try credentials.setPassword(password, for: account.credentialKey)
        } catch {
            notices.post(.passwordNotSaved)
            Self.log.error("Keychain not writable: \(String(describing: error), privacy: .public)")
        }
    }

    public func signOut(deletingData: Bool) async {
        guard let account = session?.account ?? accountList.active else { return }
        await remove(account, deletingData: deletingData)
    }

    public func remove(_ account: Account, deletingData: Bool) async {
        guard accountList.accounts.contains(account) else { return }
        let wasActive = accountList.active == account
        if session?.account == account { await closeSession() }
        try? credentials.removePassword(for: account.credentialKey)
        accountList.remove(account)
        if deletingData {
            let location = account.location
            Library.removeData(at: location)
            DownloadsModel.removeSettings(for: location)
            LibraryContent.removeSettings(for: location, defaults: defaults)
            PlaylistsModel.removeSettings(forServer: location.serverID, defaults: defaults)
        }
        Self.log.info("Signed out, local data deleted=\(deletingData)")
        guard wasActive else { return }
        pendingAccount = nil
        launchError = nil
        if let next = accountList.active {
            if openStored(next) { refresh() }
        } else {
            stage = .needsSetup
        }
    }

    // MARK: - Sync

    public func refresh(mode: SyncMode = .automatic) {
        guard session != nil, refreshTask == nil else { return }
        refreshTask = Task {
            await performRefresh(mode: mode)
            refreshTask = nil
        }
    }

    public func refreshAndWait(mode: SyncMode = .automatic) async {
        refresh(mode: mode)
        await refreshTask?.value
    }

    public func refreshIfStale(olderThan interval: TimeInterval = 300) {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < interval { return }
        refresh()
    }

    public func refreshInBackground() async {
        await withTaskCancellationHandler {
            await refreshAndWait()
        } onCancel: {
            Task { @MainActor in self.refreshTask?.cancel() }
        }
    }

    private func stopRefresh() async {
        refreshTask?.cancel()
        await refreshTask?.value
        refreshTask = nil
    }

    private func performRefresh(mode: SyncMode) async {
        guard let session else { return }
        syncProgress = SyncProgress(phase: .checking)
        syncError = nil
        defer {
            syncProgress = nil
            lastRefresh = Date()
        }

        do {
            let summary = try await session.library.synchronize(using: session.client, mode: mode) { [weak self] progress in
                Task { @MainActor in
                    if self?.syncProgress != nil { self?.syncProgress = progress }
                }
            }
            connection = .online
            session.playback.flushPendingScrobbles()
            if summary.hasChanges || !session.content.isLoaded {
                await session.content.reload()
            }
            session.playback.restoreQueue()
            prefetchCovers()
            session.downloads.libraryDidSync()
            let seconds = Double(summary.duration.components.seconds) + Double(summary.duration.components.attoseconds) / 1e18
            Self.log.info(
                "Sync finished in \(seconds, format: .fixed(precision: 2)) s: library loaded=\(summary.didSyncLibrary), tracks +\(summary.tracks.added) ~\(summary.tracks.updated) -\(summary.tracks.removed), albums +\(summary.albums.added) ~\(summary.albums.updated) -\(summary.albums.removed), playlists +\(summary.playlists.added) ~\(summary.playlists.updated) -\(summary.playlists.removed), favorites ~\(summary.favoritesChanged)"
            )
        } catch {
            switch Notice.sync(error) {
            case nil:
                break
            case .signInRejected:
                connection = .unauthorized
                Self.log.error("Sync: sign-in rejected")
            case .serverUnreachable(let reason):
                connection = .offline(reason)
                Self.log.error("Sync: server unreachable (\(String(describing: error), privacy: .public))")
            case let notice?:
                syncError = error.localizedDescription
                notices.post(notice)
                Self.log.error("Sync failed: \(String(describing: error), privacy: .private)")
            }
        }
    }

    // MARK: - Notices

    private func announce(_ connection: Connection, after previous: Connection) {
        switch connection {
        case .offline(let reason) where !previous.isOffline:
            notices.post(.serverUnreachable(reason: reason))
        case .unauthorized where previous != .unauthorized:
            notices.post(.signInRejected)
        default:
            break
        }
    }

    private func handle(_ action: Notice.Action) -> Bool {
        switch action {
        case .retrySync:
            refresh()
            return true
        case .retryStation(let id):
            guard let radio = session?.radio, let station = radio.stations.first(where: { $0.id == id }) else { return false }
            radio.play(station)
            return true
        case .signIn:
            return false
        }
    }

    // MARK: - Cover Preloading

    public func prefetchCovers(manual: Bool = false) {
        guard let session, coverPrefetchTask == nil else { return }
        guard manual || defaults.bool(forKey: SettingsKey.prefetchCovers) else { return }
        let revision = session.content.revision
        guard manual || prefetchedRevision != revision else { return }

        let ids = session.content.albums.compactMap(\.coverArt)
        guard !ids.isEmpty else { return }
        let megabytes = defaults.integer(forKey: SettingsKey.coverCacheLimit)
        let byteLimit = megabytes > 0 ? megabytes * 1_000_000 : nil
        let covers = session.covers

        coverPrefetchTask = Task {
            defer {
                if !Task.isCancelled {
                    coverPrefetch = nil
                    coverPrefetchTask = nil
                }
            }
            if !manual, await Self.isOnMeteredNetwork() {
                Self.log.info("Cover preloading: skipped, not on Wi-Fi")
                return
            }
            let (updates, continuation) = AsyncStream.makeStream(
                of: CoverPrefetch.self, bufferingPolicy: .bufferingNewest(1)
            )
            let display = Task {
                for await update in updates { coverPrefetch = update }
            }
            let summary = await covers.prefetch(ids: ids, size: .grid, byteLimit: byteLimit) { done, total in
                continuation.yield(CoverPrefetch(done: done, total: total))
            }
            continuation.finish()
            await display.value
            guard !Task.isCancelled else { return }

            if summary.isComplete { prefetchedRevision = revision }
            if summary.stoppedAtLimit {
                coverPrefetchNote = String(localized: "The cover limit has been reached; not all album covers are downloaded.")
            } else if summary.failed == 1 {
                coverPrefetchNote = String(localized: "1 album cover couldn’t be downloaded.")
            } else if summary.failed > 0 {
                coverPrefetchNote = String(localized: "\(summary.failed.formatted()) album covers couldn’t be downloaded.")
            } else {
                coverPrefetchNote = nil
            }
            if summary.downloaded > 0 || summary.failed > 0 {
                Self.log.info(
                    "Cover preloading: \(summary.downloaded) downloaded, \(summary.alreadyCached) cached, \(summary.failed) failed, limit reached=\(summary.stoppedAtLimit)"
                )
            }
        }
    }

    private func stopCoverPrefetch() {
        coverPrefetchTask?.cancel()
        coverPrefetchTask = nil
        coverPrefetch = nil
        coverPrefetchNote = nil
        prefetchedRevision = nil
    }

    private nonisolated static func isOnMeteredNetwork() async -> Bool {
        #if os(iOS)
        for await path in NWPathMonitor() {
            return path.isExpensive || path.isConstrained
        }
        #endif
        return false
    }

    // MARK: - Cover Cache

    public func pruneCoverCache() {
        guard let covers = session?.covers else { return }
        let limit = defaults.integer(forKey: SettingsKey.coverCacheLimit)
        guard limit > 0 else { return }
        Task {
            let removed = await covers.prune(toBytes: limit * 1_000_000)
            if removed > 0 { Self.log.info("Cover cache: \(removed) files removed") }
        }
    }
}

private nonisolated struct TestCredentialStore: CredentialStore {
    let password: String

    func password(for key: CredentialKey) -> String? { password }

    func setPassword(_ password: String, for key: CredentialKey) {}

    func removePassword(for key: CredentialKey) {}
}
