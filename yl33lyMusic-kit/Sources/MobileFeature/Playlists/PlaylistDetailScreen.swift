#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlaylistDetailScreen: View {
    let session: AppModel.Session
    let playlistID: String

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [Entry] = []
    @State private var editMode = EditMode.inactive
    @State private var isRenaming = false
    @State private var newName = ""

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
                    header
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
                    ListFooter(tracks: entries.map(\.row))
                }
            }
            .listSectionSeparator(.hidden, edges: .bottom)
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        .toolbar {
            if isEditable, !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { editButton }
            }
            if isEditable {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Rename", systemImage: "pencil") {
                            newName = title
                            isRenaming = true
                        }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) { downloadButton }
        }
        .task(id: Inputs(revision: session.content.revision, trackIDs: trackIDs)) {
            entries = makeEntries()
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Songs", systemImage: "music.note.list",
                    description: Text(emptyNote)
                )
            }
        }
        .onChange(of: summary == nil) { _, isGone in
            if isGone { dismiss() }
        }
        .alert("Playlist Name", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Save") { playlists.rename(playlistID, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var title: String { summary?.name ?? String(localized: "Playlist") }

    private var header: some View {
        VStack(spacing: Spacing.l) {
            PlaylistArtwork(coverIDs: PlaylistArtwork.coverIDs(of: entries.lazy.map(\.row)), covers: session.covers)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
                .frame(maxWidth: Self.artworkWidth)
                .padding(.top, Spacing.s)
            VStack(spacing: Spacing.xs) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .tracking(-0.4)
                    .multilineTextAlignment(.center)
                Text(Formats.count(entries.count, one: String(localized: "song"), many: String(localized: "songs")))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            PlayShuffleButtons(
                isPlaying: playback.isPlaying(fromAnyOrderOf: shownTrackIDs) && playback.isPlaying,
                play: {
                    if playback.isPlaying(fromAnyOrderOf: shownTrackIDs) {
                        playback.togglePlayPause()
                    } else {
                        playback.playInOrder(shownTrackIDs)
                    }
                },
                shuffle: { playback.playShuffled(shownTrackIDs) }
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, Spacing.s)
    }

    private static let artworkWidth: CGFloat = 248
    private var editButton: some View {
        Button(
            editMode.isEditing ? String(localized: "Done") : String(localized: "Edit"),
            systemImage: editMode.isEditing ? "checkmark" : "pencil"
        ) {
            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
        }
    }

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

    private var downloadButton: some View {
        KeepOfflineButton(
            isKept: session.downloads.isKept(playlist: playlistID), trackIDs: shownTrackIDs, downloads: session.downloads
        ) { kept in
            session.downloads.setKept(kept, playlist: playlistID)
        }
    }

    private var emptyNote: String {
        isEditable
            ? String(localized: "Add songs with “Add to Playlist” in their menu.")
            : String(localized: "This playlist is empty.")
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
#endif

