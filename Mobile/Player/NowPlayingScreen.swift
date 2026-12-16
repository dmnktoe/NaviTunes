import AudioEngine
import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Die große Wiedergabeansicht: Cover, Titel, Fortschritt, Steuerung und der Weg zur Warteschlange.
struct NowPlayingScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss
    @State private var showsQueue = false

    private var playback: Playback { session.playback }

    var body: some View {
        VStack(spacing: Spacing.xl) {
            CoverView(id: playback.track?.coverArt, size: .large, covers: session.covers)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
                // Pausiert tritt das Cover einen Schritt zurück.
                .scaleEffect(playback.isPlaying ? 1 : 0.86)
                .animation(Motion.standard, value: playback.isPlaying)
                .frame(maxWidth: CoverMetric.heroMaximum, maxHeight: .infinity)
                .accessibilityHidden(true)

            titleRow
            PlaybackScrubber(playback: playback)
            transport
            bottomRow
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Spacing.l)
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsQueue) {
            QueueScreen(session: session)
                .presentationDetents([.medium, .large])
        }
        // Die Warteschlange ist zu Ende: Es gibt nichts mehr zu zeigen.
        .onChange(of: playback.track == nil) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private var titleRow: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(playback.track?.title ?? "Nichts wird gespielt")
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
                // Die Zeile aus der Mediathek kennt den aktuellen Stand von Favorit und Bewertung.
                let row = session.content.row(for: track.id) ?? track
                Button(
                    row.isStarred ? "Favorit entfernen" : "Als Favorit markieren",
                    systemImage: row.isStarred ? "heart.fill" : "heart"
                ) {
                    session.content.setStarred(!row.isStarred, for: [row.id])
                }
                .foregroundStyle(row.isStarred ? AnyShapeStyle(.pink) : AnyShapeStyle(.primary))
                Menu("Mehr", systemImage: "ellipsis.circle") {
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
            Button("Vorheriger Titel", systemImage: "backward.fill") { playback.previous() }
                .font(.title)
            Spacer()
            Button(
                playback.isPlaying ? "Pause" : "Wiedergabe",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            .font(.system(size: 48))
            .frame(width: 64, height: 64)
            .contentTransition(.symbolEffect(.replace))
            Spacer()
            Button("Nächster Titel", systemImage: "forward.fill") { playback.next() }
                .font(.title)
            Spacer()
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.primary)
        .disabled(playback.track == nil)
    }

    private var bottomRow: some View {
        HStack {
            Button("Zufällige Wiedergabe", systemImage: "shuffle") {
                playback.setShuffled(!playback.isShuffled)
            }
            .foregroundStyle(playback.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .accessibilityValue(playback.isShuffled ? "Ein" : "Aus")
            Spacer()
            Button("Wiederholen", systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat") {
                playback.cycleRepeatMode()
            }
            .foregroundStyle(playback.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            .accessibilityValue(repeatDescription)
            Spacer()
            RoutePickerButton()
                .frame(width: 28, height: 28)
                .accessibilityLabel("Ausgabegerät")
            Spacer()
            Button("Als Nächstes", systemImage: "list.bullet") { showsQueue = true }
                .foregroundStyle(.secondary)
        }
        .labelStyle(.iconOnly)
        .font(.title3)
    }

    private var repeatDescription: String {
        switch playback.repeatMode {
        case .off: "Aus"
        case .all: "Alle"
        case .one: "Ein Titel"
        }
    }
}

/// Fortschritt und Zeiten. Eine eigene Ansicht, damit nur sie mit der laufenden Zeit neu rechnet.
private struct PlaybackScrubber: View {
    let playback: Playback

    /// Stellung des Reglers, solange der Finger ihn hält; danach gilt wieder die Wiedergabe.
    @State private var scrub: TimeInterval?

    var body: some View {
        let duration = max(playback.duration, 1)
        let position = min(scrub ?? playback.position, duration)

        VStack(spacing: Spacing.xs) {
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
            .accessibilityLabel("Position im Titel")
            .accessibilityValue(Formats.trackTime(seconds: Int(position)))

            HStack {
                Text(Formats.trackTime(seconds: Int(position)))
                Spacer()
                if playback.status == .loading {
                    Text("Lädt …")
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
