import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Eine Wiedergabeliste in ihrer Reihenfolge. Eigene Listen lassen sich umsortieren und ausdünnen.
struct PlaylistDetailScreen: View {
    let session: AppModel.Session
    let playlistID: String

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [Entry] = []

    /// Ein Titel an seiner Stelle in der Liste. Die Stelle zählt über alle Einträge der Liste, auch über
    /// solche, deren Titel die Mediathek nicht (mehr) kennt und die deshalb nicht zu sehen sind.
    private struct Entry: Identifiable {
        let position: Int
        let row: TrackRow

        var id: Int { position }
    }

    private struct Inputs: Equatable {
        var revision: Int
        var trackIDs: [String]
    }

    private var playlists: PlaylistsModel { session.playlists }
    private var playback: Playback { session.playback }
    private var summary: PlaylistsModel.Summary? { playlists.all.first { $0.id == playlistID } }
    private var isEditable: Bool { summary?.isReadOnly == false }
    private var trackIDs: [String] { playlists.tracks(of: playlistID) }

    var body: some View {
        List {
            if !entries.isEmpty {
                Section {
                    PlayShuffleButtons(
                        play: { playback.playInOrder(shownTrackIDs) },
                        shuffle: { playback.playShuffled(shownTrackIDs) }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                if isEditable {
                    rows
                        .onMove { offsets, destination in move(offsets, to: destination) }
                        .onDelete { offsets in remove(offsets) }
                } else {
                    rows
                }
            } footer: {
                if !entries.isEmpty {
                    Text(summaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.s)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(summary?.name ?? "Wiedergabeliste")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isEditable, !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
        .task(id: Inputs(revision: session.content.revision, trackIDs: trackIDs)) {
            entries = makeEntries()
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Keine Titel", systemImage: "music.note.list",
                    description: Text(emptyNote)
                )
            }
        }
        // Auf einem anderen Gerät gelöscht: zurück zur Übersicht.
        .onChange(of: summary == nil) { _, isGone in
            if isGone { dismiss() }
        }
    }

    /// Die Zeilen der Liste. Über die Stelle statt über die ID: Derselbe Titel darf mehrfach vorkommen.
    private var rows: some DynamicViewContent {
        ForEach(entries) { entry in
            Button {
                play(from: entry)
            } label: {
                TrackRowView(track: entry.row, session: session)
            }
            .buttonStyle(.plain)
            .contextMenu { TrackMenu(track: entry.row, session: session) }
        }
    }

    private var shownTrackIDs: [String] { entries.map { $0.row.id } }

    private var summaryText: String {
        Formats.summary(
            tracks: entries.count,
            seconds: entries.reduce(0) { $0 + $1.row.duration },
            bytes: entries.reduce(0) { $0 + $1.row.size }
        )
    }

    private var emptyNote: String {
        isEditable
            ? "Füge Titel über ihr Menü „Zu Wiedergabeliste hinzufügen“ hinzu."
            : "Diese Wiedergabeliste ist leer."
    }

    private func makeEntries() -> [Entry] {
        let content = session.content
        var result: [Entry] = []
        for (position, id) in trackIDs.enumerated() {
            if let row = content.row(for: id) {
                result.append(Entry(position: position, row: row))
            }
        }
        return result
    }

    private func play(from entry: Entry) {
        let index = entries.firstIndex { $0.position == entry.position }
        playback.play(trackIDs: shownTrackIDs, startAt: index)
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        let ids = trackIDs
        let target = destination < entries.count ? entries[destination].position : ids.count
        let reordered = PlaylistOrder.moving(offsets.map { entries[$0].position }, before: target, in: ids)
        playlists.setTracks(reordered, for: playlistID)
    }

    private func remove(_ offsets: IndexSet) {
        let remaining = PlaylistOrder.removing(offsets.map { entries[$0].position }, from: trackIDs)
        playlists.setTracks(remaining, for: playlistID)
    }
}
