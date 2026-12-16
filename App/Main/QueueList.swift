import AudioEngine
import LibraryStore
import NaviTunesUI
import SwiftUI

/// „Als Nächstes“: was nach dem laufenden Titel kommt. Doppelklick springt dorthin.
struct QueueList: View {
    let playback: Playback
    let content: LibraryContent

    /// So viele Titel zeigt die Liste höchstens; die Warteschlange kann die ganze Mediathek enthalten.
    private static let limit = 200

    var body: some View {
        let upcoming = playback.queue.upcoming
        let shown = Array(upcoming.prefix(Self.limit))
        let rows = Dictionary(content.rows(for: Set(shown.map(\.trackID))).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        VStack(spacing: 0) {
            HStack {
                Text("Als Nächstes")
                    .font(.headline)
                Spacer()
                Button("Leeren") { playback.clearUpcoming() }
                    .disabled(upcoming.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()

            if shown.isEmpty {
                ContentUnavailableView(
                    "Keine weiteren Titel", systemImage: "music.note.list",
                    description: Text(emptyNote)
                )
            } else {
                List {
                    ForEach(shown) { entry in
                        QueueRow(track: rows[entry.trackID])
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { playback.jump(to: entry.id) }
                            .contextMenu {
                                Button("Jetzt spielen") { playback.jump(to: entry.id) }
                                Button("Aus Warteschlange entfernen") { playback.removeFromQueue([entry.id]) }
                            }
                    }
                    if upcoming.count > shown.count {
                        Text("und \((upcoming.count - shown.count).formatted()) weitere")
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
        case .off: "Nach dem laufenden Titel endet die Wiedergabe."
        case .all: "Danach beginnt die Warteschlange von vorn."
        case .one: "Der laufende Titel wiederholt sich."
        }
    }
}

private struct QueueRow: View {
    let track: TrackRow?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(track?.title ?? "Unbekannter Titel")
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
