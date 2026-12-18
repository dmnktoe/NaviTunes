#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct DailyMixPageView: View {
    let session: AppModel.Session

    @State private var mix = DailyMix()
    @State private var sort: TrackSort?
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsHeader = true

    private var playback: Playback { session.playback }

    var body: some View {
        VStack(spacing: 0) {
            poster
            NumberedTrackList(trackIDs: mix.trackIDs, session: session, sort: $sort, editing: nil) {
                ContentUnavailableView(
                    String(localized: "Mix of the Day"), systemImage: "sparkles",
                    description: Text("Mark a few songs as favorites to get a mix every day.")
                )
            }
        }
        .environment(\.offersPlaylistHeader, true)
        .animation(CollapsibleHeader.motion, value: showsHeader)
        .task(id: session.content.revision) {
            guard session.content.isLoaded else { return }
            mix = await DailyMix.make(from: session.content.tracks)
        }
    }

    @ViewBuilder
    private var poster: some View {
        if !mix.trackIDs.isEmpty {
            let isCurrent = playback.isPlaying(from: mix.trackIDs)
            DailyMixPoster(
                eyebrow: String(localized: "Mix of the Day"),
                title: mix.title,
                detail: summary,
                date: .now,
                coverIDs: mix.coverIDs,
                covers: session.covers,
                isPlaying: isCurrent && playback.isPlaying,
                play: {
                    if isCurrent { playback.togglePlayPause() } else { PagePlayback.play(mix.trackIDs, with: playback) }
                },
                shuffle: { PagePlayback.shuffle(mix.trackIDs, with: playback) }
            )
            .frame(height: Self.posterHeight)
            .collapsible(isShown: showsHeader, height: Self.posterHeight)
        }
    }

    private var summary: String {
        [Formats.songCount(mix.trackIDs.count), Formats.totalDuration(seconds: mix.duration)].joined(separator: " · ")
    }

    private static let posterHeight: CGFloat = 280
}
#endif
