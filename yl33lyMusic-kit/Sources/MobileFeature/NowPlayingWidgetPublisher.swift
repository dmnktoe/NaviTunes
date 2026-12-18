#if os(iOS)
import CoreGraphics
import Foundation
import LibraryStore
import yl33lyMusicCore
import NowPlayingShare
import Observation
import OSLog
import UIKit
import WidgetKit

final class NowPlayingWidgetPublisher {
    static let shared = NowPlayingWidgetPublisher()

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Widgets")

    private struct Artwork: Equatable {
        var coverArt: String
        var artwork: String?
        var thumbnail: String?
        var tint: WidgetTint?
    }

    private struct Station {
        var id: String
        var name: String
        var streamTitle: String?
        var isPlaying: Bool
        var image: CGImage?
    }

    private enum ArtworkSource {
        case cover(String)
        case station(String, CGImage?)

        var id: String {
            switch self {
            case .cover(let id): id
            case .station(let id, _): "station-\(id)"
            }
        }
    }

    private struct Observed {
        var track: TrackRow?
        var station: Station?
        var isPlaying: Bool
        var covers: CoverArtCache?
        var content: LibraryContent?
        var revision: Int?

        var artworkSource: ArtworkSource? {
            if let station { return .station(station.id, station.image) }
            return track?.coverArt.map { .cover($0) }
        }
    }

    private weak var app: AppModel?
    private var isStarted = false
    private var hasPublished = false
    private var shown: NowPlayingSnapshot?
    private var artwork: Artwork?
    private var artworkTask: Task<Void, Never>?
    private var requested: String?
    private var tints: [String: WidgetTint] = [:]
    private var shelf: WidgetShelf?
    private var shelfRevision: Int?
    private var shelfTask: Task<Void, Never>?
    private var observed: Observed?
    private var terminationObserver: (any NSObjectProtocol)?

    func start(app: AppModel) {
        guard !isStarted else { return }
        isStarted = true
        self.app = app
        if !NowPlayingShare.isAvailable {
            Self.log.error("The app group container is missing; widgets get no data. Sign the app with its entitlements.")
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishStopped() }
        }
        observe()
    }

    private func observe() {
        guard let app else { return }
        let observed = withObservationTracking {
            let session = app.session
            let playback = session?.playback
            let radio = session?.radio
            let station = radio?.station.map {
                Station(
                    id: $0.id, name: $0.name, streamTitle: radio?.streamTitle, isPlaying: radio?.isPlaying ?? false,
                    image: radio?.stationImage
                )
            }
            return Observed(
                track: playback?.track,
                station: station,
                isPlaying: playback?.isPlaying ?? false,
                covers: session?.covers,
                content: session?.content,
                revision: session?.content.isLoaded == true ? session?.content.revision : nil
            )
        } onChange: { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.observe() }
        }
        self.observed = observed
        updateArtwork(from: observed.artworkSource, covers: observed.covers)
        publishNowPlaying()
        if observed.revision != shelfRevision {
            shelfRevision = observed.revision
            scheduleShelf(content: observed.content, covers: observed.covers)
        }
    }

    // MARK: - Now Playing

    private func updateArtwork(from source: ArtworkSource?, covers: CoverArtCache?) {
        guard let source else {
            artworkTask?.cancel()
            requested = nil
            artwork = nil
            return
        }
        let id = source.id
        if artwork?.coverArt == id, artwork?.artwork != nil || requested == id { return }
        let artworkKey = NowPlayingShare.coverKey(id: id, size: .artwork)
        let thumbnailKey = NowPlayingShare.coverKey(id: id, size: .thumbnail)
        if let tint = tints[id], NowPlayingShare.hasCover(artworkKey), NowPlayingShare.hasCover(thumbnailKey) {
            artworkTask?.cancel()
            requested = nil
            artwork = Artwork(coverArt: id, artwork: artworkKey, thumbnail: thumbnailKey, tint: tint)
            return
        }
        let load: (() async -> WidgetArtwork.Rendered?)?
        switch source {
        case .cover(let coverArt):
            load = covers.map { covers in
                {
                    guard let data = try? await covers.data(id: coverArt, size: .grid) else { return nil }
                    return await WidgetArtwork.render(data, sizes: WidgetCoverSize.allCases)
                }
            }
        case .station(_, let image):
            load = image.map { image in { await WidgetArtwork.render(image, sizes: WidgetCoverSize.allCases) } }
        }
        guard artwork?.coverArt != id || load != nil else { return }
        artworkTask?.cancel()
        requested = nil
        artwork = Artwork(coverArt: id)
        guard let load else { return }
        requested = id
        artworkTask = Task {
            let rendered = await load()
            guard !Task.isCancelled, requested == id, let rendered else { return }
            requested = nil
            for (size, file) in rendered.files {
                NowPlayingShare.writeCover(file, key: NowPlayingShare.coverKey(id: id, size: size))
            }
            if let tint = rendered.tint { tints[id] = tint }
            artwork = Artwork(
                coverArt: id,
                artwork: rendered.files[.artwork] == nil ? nil : artworkKey,
                thumbnail: rendered.files[.thumbnail] == nil ? nil : thumbnailKey,
                tint: rendered.tint
            )
            publishNowPlaying()
        }
    }

    private func publishNowPlaying() {
        guard let observed else { return }
        let snapshot = nowPlaying(observed)
        guard !hasPublished || snapshot != shown else { return }
        hasPublished = true
        shown = snapshot
        NowPlayingShare.write(snapshot)
        pruneCovers()
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingShare.Kind.nowPlaying)
    }

    private func publishStopped() {
        guard var snapshot = shown, snapshot.isPlaying else { return }
        snapshot.isPlaying = false
        shown = snapshot
        NowPlayingShare.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingShare.Kind.nowPlaying)
    }

    private func nowPlaying(_ observed: Observed) -> NowPlayingSnapshot? {
        if let station = observed.station {
            return NowPlayingSnapshot(
                trackID: ArtworkSource.station(station.id, nil).id, albumID: nil, title: station.name,
                artist: Self.liveSubtitle(station), isPlaying: station.isPlaying,
                cover: artwork?.artwork, tint: artwork?.tint, isLive: true
            )
        }
        return observed.track.map {
            NowPlayingSnapshot(
                trackID: $0.id, albumID: $0.albumID, title: $0.title, artist: $0.artist, isPlaying: observed.isPlaying,
                cover: artwork?.artwork, tint: artwork?.tint
            )
        }
    }

    private static func liveSubtitle(_ station: Station) -> String {
        station.streamTitle ?? String(localized: "Internet Radio")
    }

    // MARK: - Recently and Most Played

    private func scheduleShelf(content: LibraryContent?, covers: CoverArtCache?) {
        shelfTask?.cancel()
        guard let content, let covers else { return }
        let tracks = content.tracks
        let albums = content.albums
        let historyStart = content.historyStart
        shelfTask = Task {
            try? await Task.sleep(for: Self.shelfDelay)
            guard !Task.isCancelled else { return }
            let picked = await Self.pick(tracks: tracks, albums: albums, since: historyStart)
            var recentlyPlayed: [WidgetItem] = []
            for album in picked.albums {
                let size: WidgetCoverSize = recentlyPlayed.isEmpty ? .artwork : .thumbnail
                let cover = await thumbnail(for: album.coverArt, size: size, covers: covers)
                recentlyPlayed.append(WidgetItem(id: album.id, title: album.name, subtitle: album.artist, cover: cover))
            }
            var mostPlayed: [WidgetItem] = []
            for track in picked.tracks {
                let cover = await thumbnail(for: track.coverArt, size: .thumbnail, covers: covers)
                mostPlayed.append(WidgetItem(id: track.id, title: track.title, subtitle: track.artist, cover: cover, playCount: track.playCount))
            }
            guard !Task.isCancelled else { return }
            let new = WidgetShelf(recentlyPlayed: recentlyPlayed, mostPlayed: mostPlayed)
            guard new != shelf else { return }
            shelf = new
            NowPlayingShare.write(new)
            pruneCovers()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func thumbnail(for coverArt: String?, size: WidgetCoverSize, covers: CoverArtCache) async -> String? {
        guard let coverArt else { return nil }
        let key = NowPlayingShare.coverKey(id: coverArt, size: size)
        if NowPlayingShare.hasCover(key) { return key }
        guard let data = try? await covers.data(id: coverArt, size: .grid), !Task.isCancelled else { return nil }
        let rendered = await WidgetArtwork.render(data, sizes: [size])
        guard let file = rendered.files[size] else { return nil }
        NowPlayingShare.writeCover(file, key: key)
        return key
    }

    @concurrent
    private nonisolated static func pick(
        tracks: [TrackRow], albums: [AlbumRow], since start: Date?
    ) async -> (albums: [AlbumRow], tracks: [TrackRow]) {
        let albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var recent: [AlbumRow] = []
        let played = tracks.filter { ($0.lastPlayed ?? .distantPast) > start ?? .distantPast }.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        for track in played {
            guard let id = track.albumID, seen.insert(id).inserted, let album = albumsByID[id] else { continue }
            recent.append(album)
            if recent.count == WidgetShelf.recentlyPlayedLimit { break }
        }
        let topIDs = BuiltInSmartListRules.mostPlayed(in: tracks).prefix(WidgetShelf.mostPlayedLimit)
        let tracksByID = Dictionary(tracks.filter { topIDs.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return (recent, topIDs.compactMap { tracksByID[$0] })
    }

    private func pruneCovers() {
        var keep = Set<String>()
        if let artwork {
            keep.formUnion([artwork.artwork, artwork.thumbnail].compactMap(\.self))
        }
        if let shelf {
            keep.formUnion((shelf.recentlyPlayed + shelf.mostPlayed).compactMap(\.cover))
        }
        guard shelf != nil else { return }
        NowPlayingShare.pruneCovers(keeping: keep)
    }

    private static let shelfDelay: Duration = .seconds(1)
}
#endif
