import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Der laufende Titel über der Reiterleiste. Tippen öffnet die große Ansicht.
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
                        Text(playback.track?.title ?? "Nichts wird gespielt")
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
            .accessibilityHint("Öffnet die Wiedergabe")

            Button(
                playback.isPlaying ? "Pause" : "Wiedergabe",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            // In der zusammengezogenen Leiste ist nur Platz für einen Knopf.
            if placement != .inline {
                Button("Nächster Titel", systemImage: "forward.fill") { playback.next() }
                    .disabled(playback.track == nil)
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .padding(.horizontal, Spacing.l)
    }

    private var accessibilityTitle: String {
        guard let track = playback.track else { return "Nichts wird gespielt" }
        return [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
