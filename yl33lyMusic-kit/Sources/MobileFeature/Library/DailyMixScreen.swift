#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct DailyMixScreen: View {
    let session: AppModel.Session

    @State private var mix = DailyMix()
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var playback: Playback { session.playback }

    var body: some View {
        let rows = session.content.rows(for: mix.trackIDs)
        List {
            if !mix.trackIDs.isEmpty {
                poster
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                Section {
                    TrackRows(rows: rows, session: session)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(String(localized: "Mix of the Day"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.content.revision) {
            guard session.content.isLoaded else { return }
            mix = await DailyMix.make(from: session.content.tracks)
        }
    }

    private var poster: some View {
        let isCurrent = playback.isPlaying(from: mix.trackIDs)
        return DailyMixPoster(
            eyebrow: String(localized: "Mix of the Day"),
            title: mix.title,
            detail: summary,
            date: .now,
            coverIDs: mix.coverIDs,
            covers: session.covers,
            isPlaying: isCurrent && playback.isPlaying,
            play: {
                if isCurrent { playback.togglePlayPause() } else { playback.playInOrder(mix.trackIDs) }
            },
            shuffle: { playback.playShuffled(mix.trackIDs) }
        )
        .frame(height: sizeClass == .compact ? Self.posterHeight : Self.posterHeightRegular)
    }

    private var summary: String {
        [
            Formats.count(mix.trackIDs.count, one: String(localized: "song"), many: String(localized: "songs")),
            Formats.totalDuration(seconds: mix.duration)
        ].joined(separator: " · ")
    }

    private static let posterHeight: CGFloat = 360
    private static let posterHeightRegular: CGFloat = 340
}
#endif
