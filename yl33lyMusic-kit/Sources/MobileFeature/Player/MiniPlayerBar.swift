#if os(iOS)
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct MiniPlayerBar: View {
    let session: AppModel.Session
    let open: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var playback: Playback { session.playback }
    private var radio: RadioPlayer { session.radio }

    var body: some View {
        Group {
            if let station = radio.station {
                radioBar(station)
            } else {
                musicBar
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .tint(.primary)
        .padding(.horizontal, Spacing.l)
    }

    private var musicBar: some View {
        HStack(spacing: Spacing.m) {
            Button(action: open) {
                HStack(spacing: Spacing.m) {
                    CoverView(id: playback.track?.coverArt, size: .thumbnail, covers: session.covers)
                        .frame(width: CoverMetric.accessory, height: CoverMetric.accessory)
                        .clipShape(.rect(cornerRadius: Radius.thumbnail))
                    titles(
                        playback.track?.title ?? String(localized: "Not Playing"),
                        subtitle: playback.track?.artist
                    )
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
            if placement != .inline {
                Button("Next", systemImage: "forward.fill") { playback.next() }
                    .disabled(playback.track == nil)
            }
        }
    }

    private func radioBar(_ station: InternetRadioStation) -> some View {
        HStack(spacing: Spacing.m) {
            Button(action: open) {
                HStack(spacing: Spacing.m) {
                    StationArtwork(station: station)
                        .frame(width: CoverMetric.accessory, height: CoverMetric.accessory)
                        .clipShape(.rect(cornerRadius: Radius.thumbnail))
                    titles(station.name, subtitle: radio.streamTitle ?? radio.statusText)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([station.name, radio.streamTitle ?? radio.statusText].joined(separator: ", "))
            .accessibilityHint("Opens Now Playing")

            Button(
                radio.isPlaying ? "Pause" : "Play",
                systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
            ) {
                radio.togglePlayPause()
            }
            if placement != .inline {
                Button("Stop", systemImage: "stop.fill") { radio.stop() }
            }
        }
    }

    private func titles(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    private var accessibilityTitle: String {
        guard let track = playback.track else { return String(localized: "Not Playing") }
        return [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
#endif
