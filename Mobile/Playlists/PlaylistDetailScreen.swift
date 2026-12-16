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
    private struct Entry {
        let position: Int
        let row: TrackRow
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
                        play: { playback.playInOrder(entries.map(\.row.id)) },
                        shuffle: { playback.playShuffled(entries.map(\.row.id)) }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    Button {
                        playback.play(trackIDs: entries.map(\.row.id), startAt: index)
                    } label: {
                        TrackRowView(track: entry.row, session: session)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { TrackMenu(track: entry.row, session: session) }
                }
                .onMove(perform: isEditable ? move : nil)
                .onDelete(perform: isEditable ? remove : nil)
            } footer: {
                if !entries.isEmpty {
                    Text(Formats.summary(
                        tracks: entries.count, seconds: entries.reduce(0) { $0 + $1.row.duration },
                        bytes: entries.reduce(0) { $0 + $1.row.size }
                    ))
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
            let content = session.content
            entries = trackIDs.enumerated().compactMap { position, id in
                content.row(for: id).map { Entry(position: position, row: $0) }
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Keine Titel", systemImage: "music.note.list",
                    description: Text(isEditable
                        ? "Füge Titel über ihr Menü „Zu Wiedergabeliste hinzufügen“ hinzu."
                        : "Diese Wiedergabeliste ist leer.")
                )
            }
        }
        // Auf einem anderen Gerät gelöscht: zurück zur Übersicht.
        .onChange(of: summary == nil) { _, isGone in
            if isGone { dismiss() }
        }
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
