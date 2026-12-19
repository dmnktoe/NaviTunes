#if os(macOS)
import AppKit
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct MenuBarPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    private static let width: CGFloat = 320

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
            HStack {
                Button("Open yl33ly Music", systemImage: "macwindow") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer(minLength: Spacing.s)
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
                .help("Settings")
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
        }
        .padding(Spacing.m)
        .frame(width: Self.width)
    }
}

private struct MenuBarNowPlaying: View {
    let session: AppModel.Session

    private static let upcomingLimit = 3

    private var playback: Playback { session.playback }
    private var radio: RadioPlayer { session.radio }
    private var isRadio: Bool { radio.station != nil }
    private var isPlaying: Bool { isRadio ? radio.isPlaying : playback.isPlaying }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            header
            if !isRadio, playback.track != nil {
                progress
            }
            controls
            volume
            if !isRadio {
                upNext
            }
        }
    }

    private var header: some View {
        let track = playback.track
        let station = radio.station
        let title = station?.name ?? track?.title ?? String(localized: "Not Playing")
        let subtitle = station != nil ? (radio.streamTitle ?? radio.statusText) : track?.artist
        return HStack(spacing: Spacing.m) {
            Group {
                if let station {
                    StationArtworkImage(name: station.name, image: radio.stationImage)
                } else {
                    CoverView(id: track?.coverArt, size: .grid, covers: session.covers)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if station == nil, let track {
                favorite(track)
            }
        }
        .padding(Spacing.s)
        .background(.fill.quaternary, in: .rect(cornerRadius: Radius.artwork))
    }

    private func favorite(_ track: TrackRow) -> some View {
        let starred = session.content.row(for: track.id)?.isStarred ?? track.isStarred
        let title = starred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        return Button {
            let current = session.content.row(for: track.id)?.isStarred ?? track.isStarred
            session.content.setStarred(!current, for: [track.id])
        } label: {
            Label(title, systemImage: starred ? "heart.fill" : "heart")
                .labelStyle(.iconOnly)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(starred ? AnyShapeStyle(Palette.favorite) : AnyShapeStyle(.secondary))
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityAddTraits(starred ? .isSelected : [])
    }

    private var progress: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
            let position = playback.position(at: context.date)
            let duration = playback.duration
            VStack(spacing: 0) {
                Scrubber(position: position, duration: duration, downloaded: playback.downloaded, ink: .labelColor) {
                    playback.seek(to: $0)
                }
                .disabled(duration <= 0)

                HStack {
                    Text(Formats.trackTime(seconds: Int(position)))
                    Spacer()
                    Text(Formats.trackTime(seconds: Int(duration)))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
        }
    }

    private var controls: some View {
        let hasTrack = playback.track != nil && !isRadio
        return HStack(spacing: Spacing.l) {
            Button("Previous", systemImage: "backward.fill") { playback.previous() }
                .buttonStyle(.borderless)
                .disabled(!hasTrack)
                .help("Previous")

            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                if isRadio {
                    radio.togglePlayPause()
                } else {
                    playback.togglePlayPause()
                }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .contentTransition(.symbolEffect(.replace))
            .help(isPlaying ? "Pause" : "Play")

            if isRadio {
                Button("Stop", systemImage: "stop.fill") { radio.stop() }
                    .buttonStyle(.borderless)
                    .help("Stop")
            } else {
                Button("Next", systemImage: "forward.fill") { playback.next() }
                    .buttonStyle(.borderless)
                    .disabled(!hasTrack)
                    .help("Next")
            }
        }
        .labelStyle(.iconOnly)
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

