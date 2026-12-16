import Foundation
import LibraryStore
import NavidromeKit
#if os(iOS)
import Network
#endif
import Observation
import OSLog

/// Das eingerichtete Konto. Das Passwort liegt getrennt davon im Schlüsselbund.
struct Account: Codable, Hashable {
    var baseURL: URL
    var username: String

    /// Kurzer Name für Seitenleiste und Titel, z. B. `musik.example.com`.
    var displayName: String { baseURL.host() ?? baseURL.absoluteString }

    var credentialKey: CredentialKey { CredentialKey(baseURL: baseURL, username: username) }
}

/// Zustand der ganzen App: Konto, Verbindung zum Server und Abgleich der Mediathek.
@Observable
final class AppModel {
    /// Alles, was zu einem angemeldeten Server gehört.
    struct Session {
        let account: Account
        let client: SubsonicClient
        let library: Library
        let covers: CoverArtCache
        /// Die Mediathek, wie die Ansichten sie zeigen.
        let content: LibraryContent
        let playback: Playback
        /// Wiedergabelisten bearbeiten, Auswahl in der Seitenleiste.
        let playlists: PlaylistsModel
    }

    enum Stage {
        case launching
        case needsSetup
        case ready
    }

    enum Connection: Equatable {
        /// Noch kein Kontakt in dieser Sitzung.
        case unknown
        case online
        /// Der Server antwortet nicht; die lokale Mediathek bleibt benutzbar.
        case offline(String)
        /// Der Server lehnt das gespeicherte Passwort ab.
        case unauthorized
    }

    enum SignInError: LocalizedError {
        case invalidAddress
        case missingFields

        var errorDescription: String? {
            switch self {
            case .invalidAddress: "Das ist keine gültige Server-Adresse."
            case .missingFields: "Bitte Server, Benutzer und Passwort angeben."
            }
        }
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "App")

    private(set) var stage: Stage = .launching
    private(set) var session: Session?
    private(set) var connection: Connection = .unknown

    /// Fortschritt des laufenden Abgleichs, sonst `nil`.
    private(set) var syncProgress: SyncProgress?
    /// Fehler des letzten Abgleichs, der kein Verbindungs- oder Anmeldeproblem war.
    private(set) var syncError: String?
    /// Zeitpunkt des letzten Abgleichsversuchs in dieser Sitzung.
    private(set) var lastRefresh: Date?
    /// Hinweis, wenn das Passwort nicht gesichert werden konnte.
    private(set) var credentialWarning: String?
    /// Fehler beim Öffnen der lokalen Mediathek.
    private(set) var launchError: String?
    /// Konto, dessen Passwort fehlt: füllt die Server-Einrichtung vor.
    private(set) var pendingAccount: Account?

    var isSynchronizing: Bool { syncProgress != nil }

    /// Stand beim Laden der Albumcover im Voraus.
    nonisolated struct CoverPrefetch: Equatable, Sendable {
        var done: Int
        var total: Int
    }

    /// Fortschritt, solange Albumcover im Voraus geladen werden, sonst `nil`.
    private(set) var coverPrefetch: CoverPrefetch?
    /// Hinweis, wenn der letzte Lauf nicht alle Cover holen konnte.
    private(set) var coverPrefetchNote: String?

    private let credentials: any CredentialStore
    private let defaults: UserDefaults
    private var didStart = false
    private var refreshTask: Task<Void, Never>?
    private var coverPrefetchTask: Task<Void, Never>?
    /// Stand der Mediathek (`LibraryContent.revision`), für den schon alle Cover da sind.
    private var prefetchedRevision: Int?

    init(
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

    /// Stellt beim Start die letzte Sitzung wieder her.
    func start() async {
        guard !didStart else { return }
        didStart = true
        #if os(macOS)
        HitchMonitor.startIfRequested()
        SpaceKeyGuard.install()
        #endif
        if let profile = AppProfile.name {
            Self.log.info("Profil: \(profile, privacy: .public)")
        }

        guard let account = storedAccount else {
            stage = .needsSetup
            return
        }
        let password: String?
        do {
            password = try credentials.password(for: account.credentialKey)
        } catch {
            Self.log.error("Schlüsselbund nicht lesbar: \(String(describing: error), privacy: .public)")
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
        // Neu angemeldet: Was vom alten Server lief, endet.
        session?.playback.shutdown()
        stopCoverPrefetch()
        session = Session(
            account: account, client: client, library: library, covers: covers, content: content, playback: playback,
            playlists: PlaylistsModel(library: library, client: client)
        )
        // Sofort zeigen, was der Spiegel schon hat; der Abgleich läuft daneben.
        Task { await content.reload() }
        connection = .unknown
        syncError = nil
        launchError = nil
        pendingAccount = nil
        stage = .ready
        pruneCoverCache()
    }

    // MARK: - An- und Abmelden

    /// Prüft die Zugangsdaten am Server, sichert sie und öffnet die Mediathek.
    func signIn(address: String, username: String, password: String) async throws {
        let username = username.trimmingCharacters(in: .whitespaces)
        guard !username.isEmpty, !password.isEmpty else { throw SignInError.missingFields }
        guard let baseURL = ServerConfiguration.normalizedBaseURL(from: address) else { throw SignInError.invalidAddress }

        let account = Account(baseURL: baseURL, username: username)
        let client = SubsonicClient(
            configuration: ServerConfiguration(baseURL: baseURL, username: username, password: password)
        )
        let info = try await client.ping()
        Self.log.info(
            "Angemeldet: \(info.type ?? "?", privacy: .public) \(info.serverVersion ?? "?", privacy: .public), http=\(baseURL.scheme == "http")"
        )

        await stopRefresh()
        try open(account, password: password)
        storedAccount = account
        store(password, for: account)
        connection = .online
        refresh()
    }

    /// Meldet sich mit einem neuen Passwort am selben Server an (nach `unauthorized`).
    func updatePassword(_ password: String) async throws {
        guard let account = session?.account else { return }
        try await signIn(address: account.baseURL.absoluteString, username: account.username, password: password)
    }

    private func store(_ password: String, for account: Account) {
        do {
            try credentials.setPassword(password, for: account.credentialKey)
            credentialWarning = nil
        } catch {
            credentialWarning = "Das Passwort konnte nicht im Schlüsselbund gesichert werden. Beim nächsten Start musst du es erneut eingeben."
            Self.log.error("Schlüsselbund nicht beschreibbar: \(String(describing: error), privacy: .public)")
        }
    }

    /// Vergisst Konto und Passwort. Mit `deletingData` verschwinden auch Mediathek und Cover von der Platte.
    func signOut(deletingData: Bool) async {
        guard let session else { return }
        session.playback.shutdown()
        stopCoverPrefetch()
        await stopRefresh()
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
        }
        Self.log.info("Abgemeldet, lokale Daten gelöscht=\(deletingData)")
    }

    // MARK: - Abgleich

    /// Gleicht die lokale Mediathek mit dem Server ab. Läuft schon ein Abgleich, passiert nichts.
    func refresh(mode: SyncMode = .automatic) {
        guard session != nil, refreshTask == nil else { return }
        refreshTask = Task {
            await performRefresh(mode: mode)
            refreshTask = nil
        }
    }

    /// Wie `refresh`, wartet aber, bis der Abgleich fertig ist (etwa für „Ziehen zum Aktualisieren“).
    func refreshAndWait(mode: SyncMode = .automatic) async {
        refresh(mode: mode)
        await refreshTask?.value
    }

    /// Wie `refresh`, aber nur, wenn der letzte Versuch länger als `interval` her ist.
    func refreshIfStale(olderThan interval: TimeInterval = 300) {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < interval { return }
        refresh()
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
                    // Nur solange der Abgleich läuft; verspätete Meldungen würden die Anzeige sonst wieder einschalten.
                    if self?.syncProgress != nil { self?.syncProgress = progress }
                }
            }
            connection = .online
            session.playback.flushPendingScrobbles()
            if summary.hasChanges || !session.content.isLoaded {
                await session.content.reload()
            }
            prefetchCovers()
            let seconds = Double(summary.duration.components.seconds) + Double(summary.duration.components.attoseconds) / 1e18
            Self.log.info(
                "Abgleich fertig in \(seconds, format: .fixed(precision: 2)) s: Mediathek geladen=\(summary.didSyncLibrary), Titel +\(summary.tracks.added) ~\(summary.tracks.updated) -\(summary.tracks.removed), Alben +\(summary.albums.added) ~\(summary.albums.updated) -\(summary.albums.removed), Wiedergabelisten +\(summary.playlists.added) ~\(summary.playlists.updated) -\(summary.playlists.removed), Favoriten ~\(summary.favoritesChanged)"
            )
        } catch is CancellationError {
            // Abgemeldet oder neu angemeldet: kein Fehler.
        } catch let error as NavidromeError where error.isAuthenticationFailure {
            connection = .unauthorized
            Self.log.error("Abgleich: Anmeldung abgelehnt")
        } catch let error as NavidromeError where error.isConnectivityProblem {
            connection = .offline(error.localizedDescription)
            Self.log.error("Abgleich: Server nicht erreichbar (\(String(describing: error), privacy: .public))")
        } catch {
            syncError = error.localizedDescription
            Self.log.error("Abgleich fehlgeschlagen: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Cover im Voraus

    /// Lädt die Cover aller Alben in der Größe des Albumrasters auf die Platte, damit Raster, Albumliste
    /// und Cover Flow nicht erst beim Blättern laden und die Bilder auch ohne Verbindung da sind.
    ///
    /// Läuft nach jedem Abgleich von selbst, wenn die Einstellung an ist; auf iPhone und iPad dann nur
    /// im WLAN. Was schon da ist, wird übersprungen; an der Obergrenze des Caches ist Schluss.
    /// - Parameter manual: vom Menschen angestoßen: läuft unabhängig von Einstellung und Netz.
    func prefetchCovers(manual: Bool = false) {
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
                // Abgebrochen hat `stopCoverPrefetch` schon aufgeräumt; inzwischen kann ein neuer Lauf begonnen haben.
                if !Task.isCancelled {
                    coverPrefetch = nil
                    coverPrefetchTask = nil
                }
            }
            if !manual, await Self.isOnMeteredNetwork() {
                Self.log.info("Cover im Voraus: übersprungen, kein WLAN")
                return
            }
            // Der Fortschritt kommt von beliebigen Threads; angezeigt wird immer nur der neueste Stand.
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
                coverPrefetchNote = "Die Obergrenze für Cover ist erreicht; es sind nicht alle Albumcover geladen."
            } else if summary.failed > 0 {
                coverPrefetchNote = "\(summary.failed.formatted()) Albumcover konnten nicht geladen werden."
            } else {
                coverPrefetchNote = nil
            }
            if summary.downloaded > 0 || summary.failed > 0 {
                Self.log.info(
                    "Cover im Voraus: \(summary.downloaded) geladen, \(summary.alreadyCached) vorhanden, \(summary.failed) gescheitert, Obergrenze erreicht=\(summary.stoppedAtLimit)"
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

    /// Mobilfunk, persönlicher Hotspot oder Datensparmodus: dort lädt die App nichts ungefragt in Mengen.
    private nonisolated static func isOnMeteredNetwork() async -> Bool {
        #if os(iOS)
        for await path in NWPathMonitor() {
            return path.isExpensive || path.isConstrained
        }
        #endif
        return false
    }

    // MARK: - Cover-Cache

    /// Räumt den Cover-Cache auf die eingestellte Obergrenze zusammen.
    func pruneCoverCache() {
        guard let covers = session?.covers else { return }
        let limit = defaults.integer(forKey: SettingsKey.coverCacheLimit)
        guard limit > 0 else { return }
        Task {
            let removed = await covers.prune(toBytes: limit * 1_000_000)
            if removed > 0 { Self.log.info("Cover-Cache: \(removed) Dateien entfernt") }
        }
    }
}
