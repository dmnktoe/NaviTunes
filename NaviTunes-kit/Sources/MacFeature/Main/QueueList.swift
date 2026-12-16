#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// “Up Next”: what comes after the current song. Double-clicking jumps there.
struct QueueList: View {
    let playback: Playback
    let content: LibraryContent

    /// The most songs the list shows; the queue can contain the whole library.
    private static let limit = 200

    var body: some View {
        let upcoming = playback.queue.upcoming
        let shown = Array(upcoming.prefix(Self.limit))
        let rows = Dictionary(content.rows(for: Set(shown.map(\.trackID))).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        VStack(spacing: 0) {
            HStack {
                Text("Up Next")
                    .font(.headline)
                Spacer()
                Button("Clear") { playback.clearUpcoming() }
                    .disabled(upcoming.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()

            if shown.isEmpty {
                ContentUnavailableView(
                    "No Upcoming Songs", systemImage: "music.note.list",
                    description: Text(emptyNote)
                )
            } else {
                List {
                    ForEach(shown) { entry in
                        QueueRow(track: rows[entry.trackID])
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { playback.jump(to: entry.id) }
                            .contextMenu {
                                Button("Play Now") { playback.jump(to: entry.id) }
                                Button("Remove from Up Next") { playback.removeFromQueue([entry.id]) }
                            }
                    }
                    if upcoming.count > shown.count {
                        Text("and \((upcoming.count - shown.count).formatted()) more")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 320, height: 380)
    }

    private var emptyNote: String {
        switch playback.repeatMode {
        case .off: String(localized: "Playback stops after the current song.")
        case .all: String(localized: "After that, the queue starts again from the beginning.")
        case .one: String(localized: "The current song repeats.")
        }
    }
}

private struct QueueRow: View {
    let track: TrackRow?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(track?.title ?? String(localized: "Unknown Song"))
                Text([track?.artist, track?.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(Formats.trackTime(seconds: track?.duration ?? 0))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
