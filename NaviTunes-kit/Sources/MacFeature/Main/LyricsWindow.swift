#if os(macOS)
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

/// The Lyrics window (Controls ▸ Show Lyrics): the lyrics of the current song. Synced lyrics scroll with
/// the music and emphasise the line being sung; clicking a line jumps there.
struct LyricsWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let session = app.session {
                LyricsPane(session: session)
            } else {
                ContentUnavailableView("Not Playing", systemImage: "quote.bubble")
            }
        }
        .frame(minWidth: 280, idealWidth: 360, minHeight: 320, idealHeight: 520)
    }
}

private struct LyricsPane: View {
    let session: AppModel.Session

    private var model: LyricsModel { session.lyrics }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Loads when the window opens and with every new song while it is open.
        .task(id: session.playback.track?.id) {
            await model.load()
        }
    }

    private var header: some View {
        VStack(spacing: Spacing.xxs) {
            Text(session.playback.track?.title ?? String(localized: "Not Playing"))
                .font(.headline)
            if let artist = session.playback.track?.artist {
                Text(artist)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(Spacing.m)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        if session.playback.track == nil {
            ContentUnavailableView("Not Playing", systemImage: "music.note")
        } else if let lyrics = model.lyrics {
            if lyrics.isSynced {
                SyncedLyricsView(lyrics: lyrics, model: model, playback: session.playback)
            } else {
                PlainLyricsView(lyrics: lyrics)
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

/// Timed lyrics: the current line stands out and stays in the middle.
private struct SyncedLyricsView: View {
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
                LazyVStack(alignment: .leading, spacing: Spacing.m) {
                    ForEach(lyrics.lines) { line in
                        LyricsLineButton(line: line, isCurrent: line.id == current) {
                            if let start = line.start { playback.seek(to: start) }
                        }
                        .id(line.id)
                    }
                }
                .padding(Spacing.xl)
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

private struct LyricsLineButton: View {
    let line: Lyrics.Line
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(line.text)
                .font(.title3.weight(isCurrent ? .bold : .regular))
                .foregroundStyle(isCurrent ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isCurrent)
        .help("Play from Here")
    }
}

/// Lyrics without times: plain text to read and select.
private struct PlainLyricsView: View {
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
