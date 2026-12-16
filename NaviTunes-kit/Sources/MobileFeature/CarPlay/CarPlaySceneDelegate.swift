#if os(iOS)
import CarPlay
import DesignSystem
import LibraryStore
import NaviTunesCore
import Observation
import OSLog
import SwiftData
import UIKit

/// NaviTunes in the car: three tabs with the playlists, the recently added albums and three smart lists.
/// Choosing an entry plays it and shows the system's Now Playing screen.
///
/// CarPlay creates this delegate itself, from the scene manifest in Info.plist
/// (`MobileFeature.CarPlaySceneDelegate`), so nothing can hand it the model. It reaches the process's one
/// `AppModel` through `model`, which `MobileScene` sets when the app struct builds its scenes; that
/// happens at launch, before any scene connects. The Mac app's `AppDelegate.model` works the same way.
public final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    /// The app's model. Weak: the app struct owns it.
    public static weak var model: AppModel?

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "CarPlay")
    /// The smart lists that make sense without looking: no browsing, just play.
    private nonisolated static let smartLists: [SmartList] = [.favorites, .recentlyPlayed, .mostPlayed]
    /// CarPlay shows only so many rows anyway; more would only cost time.
    private static let itemLimit = 100

    private var interfaceController: CPInterfaceController?
    private var playlistsTemplate: CPListTemplate?
    private var albumsTemplate: CPListTemplate?
    private var smartListsTemplate: CPListTemplate?
    private var reloadTask: Task<Void, Never>?
    private var coverTask: Task<Void, Never>?
    /// Rows whose cover is still loading, with the cover's ID.
    private var pendingCovers: [(item: CPListItem, cover: String)] = []

    // MARK: - Scene

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        let playlists = Self.listTemplate(title: String(localized: "Playlists"), systemImage: "music.note.list")
        let albums = Self.listTemplate(title: String(localized: "Recently Added"), systemImage: "square.stack")
        let smartLists = Self.listTemplate(title: String(localized: "Smart Playlists"), systemImage: "gearshape")
        playlistsTemplate = playlists
        albumsTemplate = albums
        smartListsTemplate = smartLists
        interfaceController.setRootTemplate(
            CPTabBarTemplate(templates: [playlists, albums, smartLists]), animated: false, completion: nil
        )

        guard let model = Self.model else {
            Self.log.error("CarPlay connected before the app created its model")
            showSignedOut()
            return
        }
        // The phone may be locked: then CarPlay is the only scene, and nothing else starts the model.
        Task { await model.start() }
        NowPlayingWidgetPublisher.shared.start(app: model)
        observe()
    }

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        reloadTask?.cancel()
        coverTask?.cancel()
        pendingCovers = []
        playlistsTemplate = nil
        albumsTemplate = nil
        smartListsTemplate = nil
        self.interfaceController = nil
    }

    // MARK: - Contents

    /// Fills the lists now and again whenever the library or the session changes.
    private func observe() {
        guard let model = Self.model, interfaceController != nil else { return }
        withObservationTracking {
            reload(model)
        } onChange: { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.observe() }
        }
    }

    /// Reads what the lists show. What is read here directly (session, library contents) is observed;
    /// the playlists are read from the mirror once per change, which follows every sync.
    private func reload(_ model: AppModel) {
        guard let session = model.session else {
            showSignedOut()
            return
        }
        let content = session.content
        let albums = content.albums
        let tracks = content.tracks
        reloadTask?.cancel()
        reloadTask = Task {
            let recent = await Self.recentAlbums(albums, limit: Self.itemLimit)
            let smart = await Self.smartListContents(tracks)
            guard !Task.isCancelled else { return }
            fill(session: session, recent: recent, smart: smart)
        }
    }

    private func fill(session: AppModel.Session, recent: [AlbumRow], smart: [SmartList: [String]]) {
        pendingCovers = []
        playlistsTemplate?.updateSections([CPListSection(items: playlistItems(session))])
        albumsTemplate?.updateSections([CPListSection(items: albumItems(recent, session: session))])
        smartListsTemplate?.updateSections([CPListSection(items: smartListItems(smart, session: session))])
        coverTask?.cancel()
        let covers = session.covers
        coverTask = Task { [weak self] in await self?.loadCovers(covers) }
    }

    private func playlistItems(_ session: AppModel.Session) -> [CPListItem] {
        // Read from the mirror directly: the phone's views, which fill `PlaylistsModel`, may never have run.
        let descriptor = FetchDescriptor<LibraryPlaylist>(
            sortBy: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)]
        )
        let playlists = (try? session.library.container.mainContext.fetch(descriptor)) ?? []
        return playlists.prefix(Self.itemLimit).map { playlist in
            let trackIDs = playlist.trackIDs
            let item = listItem(playlist.name, detail: Self.songCount(trackIDs.count)) {
                session.playback.playInOrder(trackIDs)
            }
            if let cover = playlist.coverArt { pendingCovers.append((item, cover)) }
            return item
        }
    }

    private func albumItems(_ albums: [AlbumRow], session: AppModel.Session) -> [CPListItem] {
        albums.map { album in
            let albumID = album.id
            let item = listItem(album.name, detail: album.artist) {
                session.playback.playInOrder(session.playback.albumTrackIDs(albumID))
            }
            if let cover = album.coverArt { pendingCovers.append((item, cover)) }
            return item
        }
    }

    private func smartListItems(_ contents: [SmartList: [String]], session: AppModel.Session) -> [CPListItem] {
        Self.smartLists.map { list in
            let trackIDs = contents[list] ?? []
            let item = listItem(list.title, detail: Self.songCount(trackIDs.count)) {
                session.playback.playInOrder(trackIDs)
            }
            item.setImage(UIImage(systemName: list.systemImage))
            return item
        }
    }

    /// Without a session there is nothing to play; every tab says where to sign in.
    private func showSignedOut() {
        reloadTask?.cancel()
        coverTask?.cancel()
        pendingCovers = []
        for template in [playlistsTemplate, albumsTemplate, smartListsTemplate] {
            let item = CPListItem(text: String(localized: "Sign in to your server in NaviTunes on your iPhone."), detailText: nil)
            template?.updateSections([CPListSection(items: [item])])
        }
    }

    // MARK: - Playing

    /// A row that plays something when chosen and then shows Now Playing.
    private func listItem(_ text: String, detail: String?, play: @escaping @MainActor () -> Void) -> CPListItem {
        let item = CPListItem(text: text, detailText: detail)
        item.handler = { [weak self] _, completion in
            MainActor.assumeIsolated {
                play()
                self?.showNowPlaying()
            }
            completion()
        }
        return item
    }

    private func showNowPlaying() {
        guard let interfaceController else { return }
        let nowPlaying = CPNowPlayingTemplate.shared
        guard interfaceController.topTemplate !== nowPlaying else { return }
        interfaceController.pushTemplate(nowPlaying, animated: true, completion: nil)
    }

    // MARK: - Helpers

    private static func listTemplate(title: String, systemImage: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: systemImage)
        return template
    }

    private static func songCount(_ count: Int) -> String {
        Formats.count(count, one: String(localized: "song"), many: String(localized: "songs"))
    }

    /// Covers arrive one after another, so the first rows get theirs first.
    private func loadCovers(_ covers: CoverArtCache) async {
        let pending = pendingCovers
        for entry in pending {
            guard !Task.isCancelled else { return }
            guard let image = try? await covers.image(id: entry.cover, size: .thumbnail) else { continue }
            entry.item.setImage(UIImage(cgImage: image))
        }
    }

    /// The newest albums, newest first.
    @concurrent
    private nonisolated static func recentAlbums(_ albums: [AlbumRow], limit: Int) async -> [AlbumRow] {
        Array(
            albums.filter { $0.dateAdded != nil }
                .sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
                .prefix(limit)
        )
    }

    @concurrent
    private nonisolated static func smartListContents(_ tracks: [TrackRow]) async -> [SmartList: [String]] {
        var result: [SmartList: [String]] = [:]
        for list in smartLists {
            result[list] = list.trackIDs(in: tracks)
        }
        return result
    }
}
#endif
