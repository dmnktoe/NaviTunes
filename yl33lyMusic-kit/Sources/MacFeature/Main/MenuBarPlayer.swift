#if os(macOS)
import AppKit
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

enum MenuBarPlayerIcon: String, CaseIterable {
    case cover, app

    var title: LocalizedStringKey {
        switch self {
        case .cover: "Album Artwork"
        case .app: "App Icon"
        }
    }
}

struct MenuBarPlayerLabel: View {
    let app: AppModel

    @AppStorage(SettingsKey.menuBarPlayerIcon, store: AppProfile.defaults) private var icon = MenuBarPlayerIcon.cover
    @AppStorage(SettingsKey.menuBarShowsTitle, store: AppProfile.defaults) private var showsTitle = true
    @State private var artwork: Artwork?

    private static let iconSide: CGFloat = 16
    private static let titleLimit = 28

    private struct CoverRequest: Equatable {
        let coverID: String
        let account: Account
    }

    private struct Artwork {
        let request: CoverRequest
        let image: NSImage
    }

    private var coverRequest: CoverRequest? {
        guard icon == .cover, let session = app.session, session.radio.station == nil,
              let id = session.playback.track?.coverArt else { return nil }
        return CoverRequest(coverID: id, account: session.account)
    }

    private var currentTitle: String? {
        guard let session = app.session else { return nil }
        let title: String?
        if let station = session.radio.station {
            title = session.radio.streamTitle ?? station.name
        } else {
            title = session.playback.track?.title
        }
        guard let title, !title.isEmpty else { return nil }
        return title
    }

    private func statusIcon(withTitle: Bool) -> Image {
        let cover = artwork.flatMap { $0.request == coverRequest ? $0.image : nil }
        guard let source = cover ?? NSApp.applicationIconImage else {
            return Image(systemName: "music.note")
        }
        let side = Self.iconSide
        let box = NSSize(width: side + (withTitle ? Spacing.xs : 0), height: side)
        let icon = NSImage(size: box, flipped: false) { _ in
            let target = NSRect(x: 0, y: 0, width: side, height: side)
            if cover != nil {
                NSBezierPath(roundedRect: target, xRadius: 3, yRadius: 3).addClip()
            }
            source.draw(in: target)
            return true
        }
        return Image(nsImage: icon)
    }

    var body: some View {
        let request = coverRequest
        Group {
            if showsTitle, let title = currentTitle {
                Label {
                    Text(verbatim: title.count > Self.titleLimit ? String(title.prefix(Self.titleLimit)) + "…" : title)
                } icon: {
                    statusIcon(withTitle: true)
                }
                .labelStyle(.titleAndIcon)
                .accessibilityLabel(Text(verbatim: title))
            } else {
                Label {
                    Text(verbatim: "yl33ly Music")
                } icon: {
                    statusIcon(withTitle: false)
                }
                .labelStyle(.iconOnly)
            }
        }
        .task(id: request) {
            guard let request, let covers = app.session?.covers else {
                artwork = nil
                return
            }
            let image: CGImage?
            if let cached = covers.cachedImage(id: request.coverID, size: .thumbnail) {
                image = cached
            } else {
                image = try? await covers.image(id: request.coverID, size: .thumbnail)
            }
            guard !Task.isCancelled else { return }
            artwork = image.map { Artwork(request: request, image: NSImage(cgImage: $0, size: .zero)) }
        }
    }
}

struct MenuBarPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    private static let width: CGFloat = 332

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
            HStack(spacing: Spacing.s) {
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
            .font(.callout)
            .padding(.horizontal, Spacing.xs)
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
            .frame(width: 60, height: 60)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.tile)
                    .strokeBorder(.primary.opacity(0.10), lineWidth: Stroke.hairline)
            }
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
        .padding(Spacing.m)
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
            Image(systemName: playback.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                .frame(width: 16)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.s)
    }

    @ViewBuilder
    private var upNext: some View {
        let upcoming = Array(playback.queue.upcoming.prefix(Self.upcomingLimit))
        if !upcoming.isEmpty {
            Divider()
            Text("Up Next")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Spacing.xs)
            VStack(spacing: Spacing.xs) {
                ForEach(upcoming) { entry in
                    UpcomingRow(entry: entry, session: session)
                }
            }
        }
    }
}

private struct UpcomingRow: View {
    let entry: PlayQueue.Entry
    let session: AppModel.Session

    @State private var hovered = false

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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.xs)
            .background {
                RoundedRectangle(cornerRadius: Radius.tile)
                    .fill(.fill.tertiary)
                    .opacity(hovered ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
#endif

