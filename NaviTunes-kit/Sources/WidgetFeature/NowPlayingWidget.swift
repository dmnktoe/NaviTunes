#if os(iOS)
import NowPlayingShare
import SwiftUI
import WidgetKit

/// The Now Playing widget: the song NaviTunes is playing or last played, its artist and cover, and
/// whether it is playing. The app leaves all of this in the App Group (`NowPlayingShare`) and asks for
/// a redraw when it changes, so the timeline holds a single entry and never refreshes by itself.
/// Tapping the widget opens the app.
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
    /// Image data of the cover, as the app stored it.
    let cover: Data?

    /// What the app left in the App Group.
    static func current() -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), snapshot: NowPlayingShare.read(), cover: NowPlayingShare.readCover())
    }

    /// For the widget gallery and while loading.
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
        // The gallery shows an example while nothing has played yet.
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
