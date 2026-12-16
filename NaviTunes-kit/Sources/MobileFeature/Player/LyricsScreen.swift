#if os(iOS)
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

/// The lyrics of the current song, as a sheet over Now Playing. Synced lyrics scroll with the music and
/// emphasise the line being sung; tapping a line jumps there.
struct LyricsScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss

    private var model: LyricsModel { session.lyrics }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(session.playback.track?.title ?? String(localized: "Lyrics"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        // Loads when the sheet opens and with every new song while it is open.
        .task(id: session.playback.track?.id) {
            await model.load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.playback.track == nil {
            ContentUnavailableView("Not Playing", systemImage: "music.note")
        } else if let lyrics = model.lyrics {
            if lyrics.isSynced {
                SyncedLyrics(lyrics: lyrics, model: model, playback: session.playback)
            } else {
                PlainLyrics(lyrics: lyrics)
            }
        } else {
            status
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.state {
        case .notFound:
            ContentUnavailableView("No Lyrics Found", systemImage: "quote.bubble")
        case .unreachable:
            ContentUnavailableView {
                Label("Server Unreachable", systemImage: "wifi.slash")
            } description: {
                Text("The lyrics couldn’t be loaded.")
            } actions: {
                Button("Try Again") {
                    Task { await model.retry() }
                }
            }
        case .idle, .loading, .loaded:
            ProgressView()
        }
    }
}

/// Timed lyrics: the current line stands out and stays in the middle of the screen.
private struct SyncedLyrics: View {
    let lyrics: Lyrics
    let model: LyricsModel
    let playback: Playback

    var body: some View {
        // The current line follows the running position, four times a second while playing.
        TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
            lines(current: lyrics.currentLineIndex(at: playback.position(at: context.date)))
        }
    }

    private func lines(current: Int?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.l) {
                    ForEach(lyrics.lines) { line in
                        LyricsLine(line: line, isCurrent: line.id == current) {
                            if let start = line.start { playback.seek(to: start) }
                        }
                        .id(line.id)
                    }
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.vertical, Spacing.xxl)
            }
            .onChange(of: current, initial: true) { _, index in
                guard let index else { return }
                withAnimation(Motion.standard) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}

private struct LyricsLine: View {
    let line: Lyrics.Line
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(line.text)
                .font(.title2.weight(isCurrent ? .bold : .semibold))
                .foregroundStyle(isCurrent ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isCurrent)
        .accessibilityHint("Plays from this line")
    }
}

/// Lyrics without times: plain text to read and select.
private struct PlainLyrics: View {
    let lyrics: Lyrics

    var body: some View {
        ScrollView {
            Text(lyrics.lines.map(\.text).joined(separator: "\n"))
                .font(.title3)
                .lineSpacing(Spacing.xs)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.xl)
        }
    }
}
#endif
