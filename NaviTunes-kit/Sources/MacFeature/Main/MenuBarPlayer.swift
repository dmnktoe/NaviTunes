#if os(macOS)
import AppKit
import AudioEngine
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The player in the menu bar: the current song, the controls, the volume and what comes next.
/// `MacScenes` shows it as a `MenuBarExtra` in the window style, if the setting allows it.
struct MenuBarPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    private static let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let session = app.session {
                MenuBarNowPlaying(session: session)
            } else {
                Text("Not Signed In")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.s)
            }
            Divider()
            Button("Open NaviTunes") {
                openWindow(id: "main")
                // The menu bar panel belongs to no window: the app has to come to the front itself.
                NSApp.activate()
            }
            .buttonStyle(.borderless)
        }
        .padding(Spacing.m)
        .frame(width: Self.width)
    }
}

/// Song, controls, volume and the next songs of a signed-in session.
private struct MenuBarNowPlaying: View {
    let session: AppModel.Session

    /// How many songs of the queue the panel lists.
    private static let upcomingLimit = 3

    private var playback: Playback { session.playback }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            header
            controls
            volume
            upNext
        }
    }

    private var header: some View {
        let track = playback.track
        return HStack(spacing: Spacing.m) {
            CoverView(id: track?.coverArt, size: .grid, covers: session.covers)
                .frame(width: CoverMetric.listItem, height: CoverMetric.listItem)
                .clipShape(.rect(cornerRadius: Radius.thumbnail))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(track?.title ?? String(localized: "Not Playing"))
                    .font(.headline)
                    .lineLimit(1)
                if let track, !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var controls: some View {
        let hasTrack = playback.track != nil
        return HStack(spacing: Spacing.xl) {
            Button("Previous", systemImage: "backward.fill") { playback.previous() }
                .disabled(!hasTrack)
            Button(
                playback.isPlaying ? "Pause" : "Play",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            .font(.title)
            .contentTransition(.symbolEffect(.replace))
            Button("Next", systemImage: "forward.fill") { playback.next() }
                .disabled(!hasTrack)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .frame(maxWidth: .infinity)
    }

    private var volume: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "speaker.fill")
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            Image(systemName: "speaker.wave.3.fill")
                .accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var upNext: some View {
        let upcoming = Array(playback.queue.upcoming.prefix(Self.upcomingLimit))
        if !upcoming.isEmpty {
            Divider()
            Text("Up Next")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(upcoming) { entry in
                UpcomingRow(entry: entry, session: session)
            }
        }
    }
}

/// A song of the queue. Clicking it plays it right away.
private struct UpcomingRow: View {
    let entry: PlayQueue.Entry
    let session: AppModel.Session

    var body: some View {
        let track = session.content.row(for: entry.trackID)
        Button {
            session.playback.jump(to: entry.id)
        } label: {
            HStack(spacing: Spacing.s) {
                CoverView(id: track?.coverArt, size: .thumbnail, covers: session.covers)
                    .frame(width: CoverMetric.accessory, height: CoverMetric.accessory)
                    .clipShape(.rect(cornerRadius: Radius.thumbnail))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track?.title ?? "")
                        .lineLimit(1)
                    if let track, !track.artist.isEmpty {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
#endif
