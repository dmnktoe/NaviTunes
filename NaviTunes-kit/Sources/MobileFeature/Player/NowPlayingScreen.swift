#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The large Now Playing view: cover, song, progress, controls and the way to the queue.
/// In a regular width (iPad) the cover stands beside the controls instead of above them.
struct NowPlayingScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showsQueue = false
    @State private var showsLyrics = false

    private var playback: Playback { session.playback }

    /// Width of the controls next to the cover.
    private static let controlsWidth = CoverMetric.heroMaximum + 2 * Spacing.xxl

    var body: some View {
        Group {
            if sizeClass == .regular {
                wideLayout
            } else {
                narrowLayout
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsQueue) {
            QueueScreen(session: session)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsLyrics) {
            LyricsScreen(session: session)
        }
        // The queue has ended: there is nothing left to show.
        .onChange(of: playback.track == nil) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private var narrowLayout: some View {
        VStack(spacing: Spacing.xl) {
            cover
                .frame(maxWidth: CoverMetric.heroMaximum, maxHeight: .infinity)
            controls
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Spacing.l)
    }

    private var wideLayout: some View {
        HStack(spacing: Spacing.xxl) {
            cover
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: Spacing.xl) {
                Spacer(minLength: 0)
                controls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: Self.controlsWidth)
        }
        .padding(Spacing.xxl)
    }

    private var cover: some View {
        CoverView(id: playback.track?.coverArt, size: .large, covers: session.covers)
            .clipShape(.rect(cornerRadius: Radius.artwork))
            .elevation(.artwork)
            // When paused, the cover steps back a little.
            .scaleEffect(playback.isPlaying ? 1 : 0.86)
            .animation(Motion.standard, value: playback.isPlaying)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var controls: some View {
        titleRow
        PlaybackScrubber(playback: playback)
        transport
        bottomRow
    }

    private var titleRow: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(playback.track?.title ?? String(localized: "Not Playing"))
                    .font(.title3.weight(.semibold))
                Text(playback.track?.artist ?? "")
                    .font(.body)
                    .foregroundStyle(.secondary)
                if let notice = playback.notice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track = playback.track {
                // The library row knows the current favorite and rating state.
                let row = session.content.row(for: track.id) ?? track
                Button(
                    row.isStarred ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: row.isStarred ? "heart.fill" : "heart"
                ) {
                    session.content.setStarred(!row.isStarred, for: [row.id])
                }
                .foregroundStyle(row.isStarred ? AnyShapeStyle(.pink) : AnyShapeStyle(.primary))
                Menu("More", systemImage: "ellipsis.circle") {
                    TrackMenu(track: row, session: session)
                }
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button("Previous", systemImage: "backward.fill") { playback.previous() }
                .font(.title)
            Spacer()
            Button(
                playback.isPlaying ? "Pause" : "Play",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            .font(.system(size: 48))
            .frame(width: 64, height: 64)
            .contentTransition(.symbolEffect(.replace))
            Spacer()
            Button("Next", systemImage: "forward.fill") { playback.next() }
                .font(.title)
            Spacer()
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.primary)
        .disabled(playback.track == nil)
    }

    private var bottomRow: some View {
        HStack {
            Button("Shuffle", systemImage: "shuffle") {
                playback.setShuffled(!playback.isShuffled)
            }
            .foregroundStyle(playback.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .accessibilityValue(playback.isShuffled ? "On" : "Off")
            Spacer()
            Button("Repeat", systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat") {
                playback.cycleRepeatMode()
            }
            .foregroundStyle(playback.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            .accessibilityValue(repeatDescription)
            Spacer()
            RoutePickerButton()
                .frame(width: 28, height: 28)
                .accessibilityLabel("Output Device")
            Spacer()
            Button("Lyrics", systemImage: "quote.bubble") { showsLyrics = true }
                .foregroundStyle(.secondary)
                .disabled(playback.track == nil)
            Spacer()
            Button("Up Next", systemImage: "list.bullet") { showsQueue = true }
                .foregroundStyle(.secondary)
        }
        .labelStyle(.iconOnly)
        .font(.title3)
    }

    private var repeatDescription: String {
        switch playback.repeatMode {
        case .off: String(localized: "Off")
        case .all: String(localized: "All")
        case .one: String(localized: "One Song")
        }
    }
}

/// Progress and times. A separate view so that only it recomputes with the running time.
private struct PlaybackScrubber: View {
    let playback: Playback

    /// Slider position while a finger holds it; afterwards the playback position applies again.
    @State private var scrub: TimeInterval?

    var body: some View {
        // Four times a second while playing; standing still otherwise.
        TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
            scrubber(at: playback.position(at: context.date))
        }
    }

    private func scrubber(at playbackPosition: TimeInterval) -> some View {
        let duration = max(playback.duration, 1)
        let position = min(scrub ?? playbackPosition, duration)

        return VStack(spacing: Spacing.xs) {
            Slider(
                value: Binding(get: { position }, set: { scrub = $0 }),
                in: 0...duration,
                onEditingChanged: { isEditing in
                    if !isEditing, let scrub {
                        playback.seek(to: scrub)
                        self.scrub = nil
                    }
                }
            )
            .disabled(playback.track == nil)
            .accessibilityLabel("Playback Position")
            .accessibilityValue(Formats.trackTime(seconds: Int(position)))

            HStack {
                Text(Formats.trackTime(seconds: Int(position)))
                Spacer()
                if playback.status == .loading {
                    Text("Loading…")
                    Spacer()
                }
                Text("−" + Formats.trackTime(seconds: Int(duration - position)))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}
#endif
