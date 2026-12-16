#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// “Up Next”: what comes after the current song. Tapping jumps there, swiping removes.
struct QueueScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss

    /// The list shows at most this many songs; the queue may contain the whole library.
    private static let limit = 200

    private var playback: Playback { session.playback }

    /// A queue entry together with its track from the library.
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
                    Text("and \((upcoming.count - Self.limit).formatted()) more")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { playback.clearUpcoming() }
                        .disabled(upcoming.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView(
                        "No Upcoming Songs", systemImage: "music.note.list",
                        description: Text(emptyNote)
                    )
                }
            }
        }
    }

    private var emptyNote: String {
        switch playback.repeatMode {
        case .off: String(localized: "Playback ends after the current song.")
        case .all: String(localized: "After that, the queue starts over.")
        case .one: String(localized: "The current song repeats.")
        }
    }
}
#endif
