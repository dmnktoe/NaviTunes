#if os(iOS)
import NowPlayingShare
import SwiftUI
import WidgetKit

public struct NowPlayingWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NowPlaying", provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "Now Playing", bundle: .module))
        .description(String(localized: "The song NaviTunes is playing.", bundle: .module))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NowPlayingEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: NowPlayingSnapshot?
    let cover: Data?

    static func current() -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), snapshot: NowPlayingShare.read(), cover: NowPlayingShare.readCover())
    }

    static func placeholder() -> NowPlayingEntry {
        let snapshot = NowPlayingSnapshot(
            title: String(localized: "Song Title", bundle: .module),
            artist: String(localized: "Artist", bundle: .module),
            isPlaying: true
        )
        return NowPlayingEntry(date: Date(), snapshot: snapshot, cover: nil)
    }
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        .placeholder()
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        let entry = NowPlayingEntry.current()
        if context.isPreview, entry.snapshot == nil {
            completion(.placeholder())
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [.current()], policy: .never))
    }
}
#endif

