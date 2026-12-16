import Foundation
import LibraryStore
import NavidromeKit
#if os(iOS)
import Network
#endif
import Observation
import OSLog

/// The configured account. The password is kept separately in the keychain.
public struct Account: Codable, Hashable {
    public var baseURL: URL
    public var username: String

    /// Short name for the sidebar and titles, e.g. `music.example.com`.
    public var displayName: String { baseURL.host() ?? baseURL.absoluteString }

    public var credentialKey: CredentialKey { CredentialKey(baseURL: baseURL, username: username) }
}

/// State of the whole app: account, connection to the server and library sync.
@Observable
public final class AppModel {
    /// Everything that belongs to a signed-in server.
    public struct Session {
        public let account: Account
        public let client: SubsonicClient
        public let library: Library
        public let covers: CoverArtCache
        /// The library as the views show it.
        public let content: LibraryContent
        public let playback: Playback
        /// Playlist editing and the sidebar selection.
        public let playlists: PlaylistsModel
        /// Internet radio, beside library playback.
        public let radio: RadioPlayer
        /// Lyrics of the current track, loaded on request.
        public let lyrics: LyricsModel
        /// Smart playlists defined on this device.
        public let smartPlaylists: SmartPlaylists
        /// Songs kept on the device.
        public let downloads: DownloadsModel
    }

    public enum Stage {
        case launching
        case needsSetup
        case ready
    }

    public enum Connection: Equatable {
        /// No contact yet in this session.
        case unknown
        case online
        /// The server doesn't respond; the local library stays usable.
        case offline(String)
        /// The server rejects the saved password.
        case unauthorized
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

    public private(set) var stage: Stage = .launching
    public private(set) var session: Session?
    public private(set) var connection: Connection = .unknown

    /// Progress of the running sync, otherwise `nil`.
    public private(set) var syncProgress: SyncProgress?
    /// Error of the last sync that was not a connection or sign-in problem.
    public private(set) var syncError: String?
    /// Time of the last sync attempt in this session.
    public private(set) var lastRefresh: Date?
    /// Notice when the password could not be saved.
    public private(set) var credentialWarning: String?
    /// Error opening the local library.
    public private(set) var launchError: String?
    /// Account whose password is missing: prefills the server setup.
    public private(set) var pendingAccount: Account?

    public var isSynchronizing: Bool { syncProgress != nil }

    /// Progress of preloading the album covers.
    public nonisolated struct CoverPrefetch: Equatable, Sendable {
        public var done: Int
        public var total: Int
    }

    /// Progress while album covers are being preloaded, otherwise `nil`.
    public private(set) var coverPrefetch: CoverPrefetch?
    /// Notice when the last run could not fetch all covers.
    public private(set) var coverPrefetchNote: String?

    private let credentials: any CredentialStore
    private let defaults: UserDefaults
    private var didStart = false
    private var refreshTask: Task<Void, Never>?
    private var coverPrefetchTask: Task<Void, Never>?
    /// Library state (`LibraryContent.revision`) for which all covers are already present.
    private var prefetchedRevision: Int?

    public init(
        credentials: any CredentialStore = KeychainCredentialStore(service: AppProfile.keychainService),
        defaults: UserDefaults = AppProfile.defaults
    ) {
        self.credentials = credentials
        self.defaults = defaults
        defaults.register(defaults: [
            SettingsKey.syncOnActivate: true,
            SettingsKey.coverCacheLimit: SettingsKey.defaultCoverCacheLimit,
            SettingsKey.prefetchCovers: true,
        ])
    }

    // MARK: - Start

    /// Restores the last session at launch.
    public func start() async {
        guard !didStart else { return }
        didStart = true
        watchNetwork()
        if let profile = AppProfile.name {
            Self.log.info("Profile: \(profile, privacy: .public)")
        }

        guard let account = storedAccount else {
            stage = .needsSetup
            return
        }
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
            return
        }
        do {
            try open(account, password: password)
        } catch {
            launchError = error.localizedDescription
            pendingAccount = account
            stage = .needsSetup
            return
        }
        refresh()
    }

    private var storedAccount: Account? {
        get {
            defaults.data(forKey: SettingsKey.account).flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: SettingsKey.account)
            } else {
                defaults.removeObject(forKey: SettingsKey.account)
            }
        }
    }

    private func open(_ account: Account, password: String) throws {
        let configuration = ServerConfiguration(baseURL: account.baseURL, username: account.username, password: password)
        let client = SubsonicClient(configuration: configuration)
        let library = try Library(configuration: configuration)
        let covers = CoverArtCache(client: client, location: library.location)
        let content = LibraryContent(library: library, client: client)
        let playback = Playback(client: client, library: library, content: content, covers: covers)
        let downloads = DownloadsModel(library: library, client: client, content: content)
        let downloadStore = downloads.store
        playback.localFile = { downloadStore.localURL(for: $0) }
        // Signed in again: whatever was playing from the old server stops.
        session?.playback.shutdown()
        if let previous = session?.downloads {
            Task { await previous.shutdown() }
        }
        stopCoverPrefetch()
        session = Session(
            account: account, client: client, library: library, covers: covers, content: content, playback: playback,
            playlists: PlaylistsModel(library: library, client: client),
            radio: RadioPlayer(client: client, playback: playback),
            lyrics: LyricsModel(client: client, playback: playback),
            smartPlaylists: SmartPlaylists(location: library.location, content: content),
            downloads: downloads
        )
        // Show what the mirror already has right away; the sync runs alongside.
        Task { await content.reload() }
        connection = .unknown
        syncError = nil
        launchError = nil
        pendingAccount = nil
        stage = .ready
        pruneCoverCache()
    }

    // MARK: - Signing In and Out

    /// Checks the credentials against the server, saves them and opens the library.
    public func signIn(address: String, username: String, password: String) async throws {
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

        await stopRefresh()
        try open(account, password: password)
        storedAccount = account
        store(password, for: account)
        connection = .online
        refresh()
    }

    /// Signs in to the same server with a new password (after `unauthorized`).
    public func updatePassword(_ password: String) async throws {
        guard let account = session?.account else { return }
        try await signIn(address: account.baseURL.absoluteString, username: account.username, password: password)
    }

    private func store(_ password: String, for account: Account) {
        do {
            try credentials.setPassword(password, for: account.credentialKey)
            credentialWarning = nil
        } catch {
            credentialWarning = String(localized: "The password couldn’t be saved in the keychain. You’ll need to enter it again next time you open the app.")
            Self.log.error("Keychain not writable: \(String(describing: error), privacy: .public)")
        }
    }

    /// Forgets account and password. With `deletingData` the library and covers are also removed from disk.
    public func signOut(deletingData: Bool) async {
        guard let session else { return }
        session.playback.shutdown()
        stopCoverPrefetch()
        await stopRefresh()
        // Nothing may write into the download directory once it is deleted.
        await session.downloads.shutdown()
        try? credentials.removePassword(for: session.account.credentialKey)
        storedAccount = nil
        let location = session.library.location
        self.session = nil
        connection = .unknown
        syncError = nil
        credentialWarning = nil
        stage = .needsSetup
        if deletingData {
            Library.removeData(at: location)
            DownloadsModel.removeSettings(for: location)
        }
        Self.log.info("Signed out, local data deleted=\(deletingData)")
    }

    // MARK: - Sync

    /// Syncs the local library with the server. If a sync is already running, nothing happens.
    public func refresh(mode: SyncMode = .automatic) {
        guard session != nil, refreshTask == nil else { return }
        refreshTask = Task {
            await performRefresh(mode: mode)
            refreshTask = nil
        }
    }

    /// Like `refresh`, but waits until the sync is done (e.g. for pull to refresh).
    public func refreshAndWait(mode: SyncMode = .automatic) async {
        refresh(mode: mode)
        await refreshTask?.value
    }

    /// Like `refresh`, but only if the last attempt was more than `interval` ago.
    public func refreshIfStale(olderThan interval: TimeInterval = 300) {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < interval { return }
        refresh()
    }

    /// Background app refresh (iOS): like `refreshAndWait`, but the sync stops when the system
    /// ends the background time.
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
                    // Only while the sync runs; late updates would otherwise turn the display back on.
                    if self?.syncProgress != nil { self?.syncProgress = progress }
                }
            }
            connection = .online
            session.playback.flushPendingScrobbles()
            if summary.hasChanges || !session.content.isLoaded {
                await session.content.reload()
            }
            prefetchCovers()
            session.downloads.libraryDidSync()
            let seconds = Double(summary.duration.components.seconds) + Double(summary.duration.components.attoseconds) / 1e18
            Self.log.info(
                "Sync finished in \(seconds, format: .fixed(precision: 2)) s: library loaded=\(summary.didSyncLibrary), tracks +\(summary.tracks.added) ~\(summary.tracks.updated) -\(summary.tracks.removed), albums +\(summary.albums.added) ~\(summary.albums.updated) -\(summary.albums.removed), playlists +\(summary.playlists.added) ~\(summary.playlists.updated) -\(summary.playlists.removed), favorites ~\(summary.favoritesChanged)"
            )
        } catch is CancellationError {
            // Signed out or signed in again: not an error.
        } catch let error as NavidromeError where error.isAuthenticationFailure {
            connection = .unauthorized
            Self.log.error("Sync: sign-in rejected")
        } catch let error as NavidromeError where error.isConnectivityProblem {
            connection = .offline(error.localizedDescription)
            Self.log.error("Sync: server unreachable (\(String(describing: error), privacy: .public))")
        } catch {
            syncError = error.localizedDescription
            Self.log.error("Sync failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Cover Preloading

    /// Downloads the covers of all albums at album grid size to disk, so the grid, album list and
    /// Cover Flow don't load while scrolling and the images are there even without a connection.
    ///
    /// Runs by itself after every sync when the setting is on; on iPhone and iPad only on Wi-Fi.
    /// Whatever is already there is skipped; it stops at the cache limit.
    /// - Parameter manual: started by a person: runs regardless of the setting and the network.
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
                // When cancelled, `stopCoverPrefetch` has already cleaned up; a new run may have started meanwhile.
                if !Task.isCancelled {
                    coverPrefetch = nil
                    coverPrefetchTask = nil
                }
            }
            if !manual, await Self.isOnMeteredNetwork() {
                Self.log.info("Cover preloading: skipped, not on Wi-Fi")
                return
            }
            // Progress arrives on arbitrary threads; only the latest state is shown.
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

    /// Cellular, Personal Hotspot or Low Data Mode: there the app doesn't download in bulk without being asked.
    private nonisolated static func isOnMeteredNetwork() async -> Bool {
        #if os(iOS)
        for await path in NWPathMonitor() {
            return path.isExpensive || path.isConstrained
        }
        #endif
        return false
    }

    // MARK: - Cover Cache

    /// Trims the cover cache down to the configured limit.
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
