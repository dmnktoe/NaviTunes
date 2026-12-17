import Foundation
import LibraryStore
import NavidromeKit
#if os(iOS)
import Network
#endif
import Observation
import OSLog
import SwiftData

@Observable
public final class DownloadsModel {
    public enum Transfer: Equatable {
        case queued
        case downloading(Double?)
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Downloads")

    public private(set) var downloadedIDs: Set<String> = []
    public private(set) var transfers: [String: Transfer] = [:]
    public private(set) var failures: [String: String] = [:]
    public private(set) var totalBytes = 0
    public private(set) var keptAlbumIDs: Set<String> = []
    public private(set) var keptPlaylistIDs: Set<String> = []
    public private(set) var isWaitingForWiFi = false

    public let store: DownloadStore
    private let library: Library
    private let content: LibraryContent
    private let defaults: UserDefaults
    private let commands: AsyncStream<@Sendable (DownloadStore) async -> Void>.Continuation
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var waitingTask: Task<Void, Never>?
    @ObservationIgnored private var waiting: [DownloadStore.Request] = []

    @ObservationIgnored private let notices: NoticeCenter

    public init(
        library: Library, client: SubsonicClient, content: LibraryContent,
        defaults: UserDefaults = AppProfile.defaults, notices: NoticeCenter = NoticeCenter()
    ) {
        store = DownloadStore(client: client, location: library.location)
        self.notices = notices
        self.library = library
        self.content = content
        self.defaults = defaults
        let (stream, continuation) = AsyncStream<@Sendable (DownloadStore) async -> Void>.makeStream()
        commands = continuation

        let updates = store.updates()
        downloadedIDs = store.downloadedIDs
        totalBytes = store.totalBytes
        loadKept()

        let downloadStore = store
        tasks.append(Task {
            for await command in stream { await command(downloadStore) }
        })
        tasks.append(Task { [weak self] in
            for await update in updates { self?.apply(update) }
        })
    }

    public func shutdown() async {
        waitingTask?.cancel()
        waitingTask = nil
        waiting = []
        isWaitingForWiFi = false
        commands.finish()
        for task in tasks { task.cancel() }
        await store.cancelAll()
    }

    public static func removeSettings(for location: LibraryLocation, defaults: UserDefaults = AppProfile.defaults) {
        defaults.removeObject(forKey: keptKey(location.serverID))
    }

    // MARK: - Songs

    public func isDownloaded(_ trackID: String) -> Bool {
        downloadedIDs.contains(trackID)
    }

    public func localFile(for trackID: String) -> URL? {
        store.localURL(for: trackID)
    }

    public func download(trackIDs: [String]) {
        let requests = requests(for: trackIDs)
        guard !requests.isEmpty else { return }
        send { await $0.enqueue(requests) }
    }

    public func cancel(trackIDs: [String]) {
        let ids = trackIDs
        waiting.removeAll { ids.contains($0.trackID) }
        send { await $0.cancel(ids) }
    }

    public func remove(trackIDs: [String]) {
        let ids = Set(trackIDs)
        guard !ids.isEmpty else { return }
        let albums = Set(content.rows(for: ids).compactMap(\.albumID))
        let playlists = playlistTrackIDs()
        let keptAlbums = keptAlbumIDs.subtracting(albums)
        let keptPlaylists = keptPlaylistIDs.filter { id in ids.isDisjoint(with: playlists[id] ?? []) }
        if keptAlbums != keptAlbumIDs || keptPlaylists != keptPlaylistIDs {
            keptAlbumIDs = keptAlbums
            keptPlaylistIDs = keptPlaylists
            saveKept()
        }
        waiting.removeAll { ids.contains($0.trackID) }
        send { await $0.remove(ids) }
    }

    public func removeAll() {
        keptAlbumIDs = []
        keptPlaylistIDs = []
        saveKept()
        waitingTask?.cancel()
        waitingTask = nil
        waiting = []
        isWaitingForWiFi = false
        send { await $0.removeAll() }
    }

    public func progress(of trackIDs: [String]) -> Double {
        guard !trackIDs.isEmpty else { return 0 }
        var done = 0.0
        for id in trackIDs {
            if downloadedIDs.contains(id) {
                done += 1
            } else if case .downloading(let fraction)? = transfers[id] {
                done += fraction ?? 0
            }
        }
        return done / Double(trackIDs.count)
    }

    public func isTransferring(_ trackIDs: [String]) -> Bool {
        trackIDs.contains { transfers[$0] != nil }
    }

    // MARK: - Albums and Playlists Kept Offline

    public func isKept(album albumID: String) -> Bool {
        keptAlbumIDs.contains(albumID)
    }

    public func isKept(playlist playlistID: String) -> Bool {
        keptPlaylistIDs.contains(playlistID)
    }

    public func setKept(_ kept: Bool, album albumID: String) {
        if kept { keptAlbumIDs.insert(albumID) } else { keptAlbumIDs.remove(albumID) }
        saveKept()
        let ids = content.tracks.filter { $0.albumID == albumID }.map(\.id)
        if kept { download(trackIDs: ids) } else { release(ids) }
    }

    public func setKept(_ kept: Bool, playlist playlistID: String) {
        if kept { keptPlaylistIDs.insert(playlistID) } else { keptPlaylistIDs.remove(playlistID) }
        saveKept()
        let ids = playlistTrackIDs()[playlistID] ?? []
        if kept { download(trackIDs: ids) } else { release(ids) }
    }

    public func libraryDidSync() {
        guard content.isLoaded, !content.tracks.isEmpty, AppProfile.demoTrackCount == nil else { return }
        let all = Set(content.tracks.map(\.id))
        send { await $0.prune(keeping: all) }

        let playlists = playlistTrackIDs()
        let albums = Set(content.albums.map(\.id))
        let keptAlbums = keptAlbumIDs.intersection(albums)
        let keptPlaylists = keptPlaylistIDs.filter { playlists[$0] != nil }
        if keptAlbums != keptAlbumIDs || keptPlaylists != keptPlaylistIDs {
            keptAlbumIDs = keptAlbums
            keptPlaylistIDs = keptPlaylists
            saveKept()
        }

        let missing = wantedTrackIDs(playlists: playlists).filter { !downloadedIDs.contains($0) && transfers[$0] == nil }
        guard !missing.isEmpty else { return }
        Self.log.info("Downloads: \(missing.count) songs added to albums and playlists kept offline")
        waiting = requests(for: missing.sorted())
        startWaiting()
    }

    public func networkSettingChanged() {
        startWaiting()
    }

    // MARK: - Internals

    private func send(_ command: @escaping @Sendable (DownloadStore) async -> Void) {
        commands.yield(command)
    }

    private func requests(for trackIDs: [String]) -> [DownloadStore.Request] {
        content.rows(for: trackIDs).map { DownloadStore.Request($0) }
    }

    private func release(_ trackIDs: [String]) {
        let needed = wantedTrackIDs(playlists: playlistTrackIDs())
        let ids = Set(trackIDs).subtracting(needed)
        guard !ids.isEmpty else { return }
        waiting.removeAll { ids.contains($0.trackID) }
        send { await $0.remove(ids) }
    }

    private func wantedTrackIDs(playlists: [String: [String]]) -> Set<String> {
        var ids = Set<String>()
        if !keptAlbumIDs.isEmpty {
            for track in content.tracks {
                if let albumID = track.albumID, keptAlbumIDs.contains(albumID) { ids.insert(track.id) }
            }
        }
        for playlistID in keptPlaylistIDs {
            ids.formUnion(playlists[playlistID] ?? [])
        }
        return ids
    }

    private func playlistTrackIDs() -> [String: [String]] {
        let context = ModelContext(library.container)
        let playlists = (try? context.fetch(FetchDescriptor<LibraryPlaylist>())) ?? []
        return Dictionary(playlists.map { ($0.id, $0.trackIDs) }, uniquingKeysWith: { first, _ in first })
    }

    private func startWaiting() {
        waitingTask?.cancel()
        waitingTask = nil
        guard !waiting.isEmpty else {
            isWaitingForWiFi = false
            return
        }
        let allowsCellular = defaults.bool(forKey: SettingsKey.downloadOverCellular)
        waitingTask = Task {
            if !allowsCellular, await Self.isOnMeteredNetwork() {
                isWaitingForWiFi = true
                Self.log.info("Downloads: waiting for Wi-Fi")
                await Self.waitForUnmeteredNetwork()
            }
            guard !Task.isCancelled else { return }
            isWaitingForWiFi = false
            let requests = waiting
            waiting = []
            waitingTask = nil
            send { await $0.enqueue(requests) }
        }
    }

    private nonisolated static func isOnMeteredNetwork() async -> Bool {
        #if os(iOS)
        for await path in NWPathMonitor() {
            return path.isExpensive || path.isConstrained
        }
        #endif
        return false
    }

    private nonisolated static func waitForUnmeteredNetwork() async {
        #if os(iOS)
        for await path in NWPathMonitor() {
            if Task.isCancelled { return }
            if path.status == .satisfied, !path.isExpensive, !path.isConstrained { return }
        }
        #endif
    }

    private func apply(_ update: DownloadStore.Update) {
        let id = update.trackID
        switch update.state {
        case .queued:
            transfers[id] = .queued
            clearFailure(id)
        case .downloading(let fraction):
            guard transfers[id] != nil else { return }
            transfers[id] = .downloading(fraction)
        case .downloaded:
            clearTransfer(id)
            clearFailure(id)
            downloadedIDs.insert(id)
            totalBytes = store.totalBytes
        case .failed(let reason):
            clearTransfer(id)
            failures[id] = reason
            notices.post(.downloads(failed: failures.count, reason: reason))
        case .notDownloaded:
            clearTransfer(id)
            clearFailure(id)
            if downloadedIDs.contains(id) {
                downloadedIDs.remove(id)
                totalBytes = store.totalBytes
            }
        }
    }

    private func clearTransfer(_ id: String) {
        if transfers[id] != nil { transfers[id] = nil }
    }

    private func clearFailure(_ id: String) {
        if failures[id] != nil { failures[id] = nil }
    }

    // MARK: - Persistence

    private static func keptKey(_ serverID: String) -> String {
        "\(SettingsKey.keptOffline).\(serverID)"
    }

    private func loadKept() {
        let stored = defaults.dictionary(forKey: Self.keptKey(library.location.serverID))
        keptAlbumIDs = Set(stored?["albums"] as? [String] ?? [])
        keptPlaylistIDs = Set(stored?["playlists"] as? [String] ?? [])
    }

    private func saveKept() {
        let key = Self.keptKey(library.location.serverID)
        if keptAlbumIDs.isEmpty, keptPlaylistIDs.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(["albums": keptAlbumIDs.sorted(), "playlists": keptPlaylistIDs.sorted()], forKey: key)
        }
    }
}

