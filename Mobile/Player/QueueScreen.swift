import AudioEngine
import LibraryStore
import NaviTunesUI
import SwiftUI

/// „Als Nächstes“: was nach dem laufenden Titel kommt. Tippen springt dorthin, Wischen entfernt.
struct QueueScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss

    /// So viele Titel zeigt die Liste höchstens; die Warteschlange kann die ganze Mediathek enthalten.
    private static let limit = 200

    private var playback: Playback { session.playback }

    /// Ein Eintrag der Warteschlange samt seinem Titel aus der Mediathek.
    private struct Item: Identifiable {
        let entry: Playback.Queue.Entry
        let track: TrackRow

        var id: Int { entry.id }
    }

    var body: some View {
        let upcoming = playback.queue.upcoming
        let content = session.content
        let shown = upcoming.prefix(Self.limit).compactMap { entry in
            content.row(for: entry.trackID).map { Item(entry: entry, track: $0) }
        }

        NavigationStack {
            List {
                ForEach(shown) { item in
                    Button {
                        playback.jump(to: item.entry.id)
                    } label: {
                        TrackLabel(track: item.track, covers: session.covers)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    playback.removeFromQueue(Set(offsets.map { shown[$0].entry.id }))
                }
                if upcoming.count > Self.limit {
                    Text("und \((upcoming.count - Self.limit).formatted()) weitere")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Als Nächstes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Leeren") { playback.clearUpcoming() }
                        .disabled(upcoming.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView(
                        "Keine weiteren Titel", systemImage: "music.note.list",
                        description: Text(emptyNote)
                    )
                }
            }
        }
    }

    private var emptyNote: String {
        switch playback.repeatMode {
        case .off: "Nach dem laufenden Titel endet die Wiedergabe."
        case .all: "Danach beginnt die Warteschlange von vorn."
        case .one: "Der laufende Titel wiederholt sich."
        }
    }
}
