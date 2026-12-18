#if os(iOS)
import NowPlayingShare
import SwiftUI
import WidgetKit

public struct NowPlayingWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: NowPlayingShare.Kind.nowPlaying, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "Now Playing", bundle: .module))
        .description(String(localized: "The song yl33ly Music is playing, with the albums you played last.", bundle: .module))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct NowPlayingEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: NowPlayingSnapshot?
    let shelf: WidgetShelf

    var resume: WidgetItem? {
        snapshot == nil ? shelf.recentlyPlayed.first : nil
    }

    var recentlyPlayed: [WidgetItem] {
        let shown = snapshot?.albumID ?? resume?.id
        return Array(shelf.recentlyPlayed.filter { $0.id != shown }.prefix(Self.recentRows))
    }

    static let recentRows = 3

    static func current() -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), snapshot: NowPlayingShare.read(), shelf: NowPlayingShare.readShelf() ?? WidgetShelf())
    }

    static func placeholder() -> NowPlayingEntry {
        let snapshot = NowPlayingSnapshot(
            trackID: "",
            albumID: nil,
            title: String(localized: "Song Title", bundle: .module),
            artist: String(localized: "Artist", bundle: .module),
            isPlaying: true,
            tint: .brandTop
        )
        return NowPlayingEntry(date: Date(), snapshot: snapshot, shelf: .sample)
    }
}

extension WidgetShelf {
    static var sample: WidgetShelf {
        let album = String(localized: "Album Title", bundle: .module)
        let artist = String(localized: "Artist", bundle: .module)
        let song = String(localized: "Song Title", bundle: .module)
        return WidgetShelf(
            recentlyPlayed: (1...WidgetShelf.recentlyPlayedLimit).map { WidgetItem(id: "album-\($0)", title: album, subtitle: artist) },
            mostPlayed: (1...WidgetShelf.mostPlayedLimit).map {
                WidgetItem(id: "song-\($0)", title: song, subtitle: artist, playCount: (WidgetShelf.mostPlayedLimit + 1 - $0) * 12)
            }
        )
    }
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        .placeholder()
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        let entry = NowPlayingEntry.current()
        completion(context.isPreview && entry.snapshot == nil ? .placeholder() : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [.current()], policy: .never))
    }
}
#endif
