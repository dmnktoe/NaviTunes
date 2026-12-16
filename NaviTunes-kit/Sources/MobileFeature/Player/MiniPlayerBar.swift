#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The current song above the tab bar. Tapping opens the large view.
struct MiniPlayerBar: View {
    let session: AppModel.Session
    let open: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var playback: Playback { session.playback }

    var body: some View {
        HStack(spacing: Spacing.m) {
            Button(action: open) {
                HStack(spacing: Spacing.m) {
                    CoverView(id: playback.track?.coverArt, size: .thumbnail, covers: session.covers)
                        .frame(width: CoverMetric.accessory, height: CoverMetric.accessory)
                        .clipShape(.rect(cornerRadius: Radius.thumbnail))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(playback.track?.title ?? String(localized: "Not Playing"))
                            .font(.subheadline.weight(.semibold))
                        if let artist = playback.track?.artist, !artist.isEmpty {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(playback.track == nil)
            .accessibilityLabel(accessibilityTitle)
            .accessibilityHint("Opens Now Playing")

            Button(
                playback.isPlaying ? "Pause" : "Play",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            // The collapsed bar only has room for one button.
            if placement != .inline {
                Button("Next", systemImage: "forward.fill") { playback.next() }
                    .disabled(playback.track == nil)
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .padding(.horizontal, Spacing.l)
    }

    private var accessibilityTitle: String {
        guard let track = playback.track else { return String(localized: "Not Playing") }
        return [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
#endif
