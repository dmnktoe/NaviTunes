#if os(iOS)
import DesignSystem
import NaviTunesCore
import SwiftUI
import Tokens

/// All playlists on the server. Your own can be created, renamed and deleted.
struct PlaylistListScreen: View {
    let session: AppModel.Session

    @State private var newName = ""
    @State private var renamingID: String?
    @State private var deleting: PlaylistsModel.Summary?

    private var playlists: PlaylistsModel { session.playlists }

    var body: some View {
        List {
            ForEach(playlists.all) { playlist in
                NavigationLink(value: MobileRoute.playlist(playlist.id)) {
                    Label {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(playlist.name)
                            Text(Formats.count(playlists.tracks(of: playlist.id).count, one: String(localized: "song"), many: String(localized: "songs")))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: playlist.isReadOnly ? "gearshape" : "music.note.list")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !playlist.isReadOnly {
                        Button("Delete", systemImage: "trash") { deleting = playlist }
                            .tint(.red)
                        Button("Rename", systemImage: "pencil") { beginRenaming(playlist) }
                    }
                }
                .contextMenu {
                    let ids = playlists.tracks(of: playlist.id)
                    Button("Play", systemImage: "play") { session.playback.playInOrder(ids) }
                    Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(ids) }
                    if !playlist.isReadOnly {
                        Divider()
                        Button("Rename", systemImage: "pencil") { beginRenaming(playlist) }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = playlist }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Playlist", systemImage: "plus") { playlists.create() }
            }
        }
        .overlay {
            if playlists.all.isEmpty {
                ContentUnavailableView(
                    "No Playlists", systemImage: "music.note.list",
                    description: Text("Tap the plus button to create one.")
                )
            }
        }
        // A new playlist asks to be named as soon as the server has created it.
        .onChange(of: playlists.renaming) { _, id in
            guard let id else { return }
            playlists.renaming = nil
            newName = playlists.all.first { $0.id == id }?.name ?? PlaylistsModel.untitled
            renamingID = id
        }
        .alert(
            "Playlist Name",
            isPresented: Binding(get: { renamingID != nil }, set: { if !$0 { renamingID = nil } })
        ) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let renamingID { playlists.rename(renamingID, to: newName) }
                renamingID = nil
            }
            Button("Cancel", role: .cancel) { renamingID = nil }
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                if let deleting { playlists.delete(deleting.id) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("The playlist is also removed from the server. Its songs stay in your library.")
        }
    }

    private func beginRenaming(_ playlist: PlaylistsModel.Summary) {
        newName = playlist.name
        renamingID = playlist.id
    }
}
#endif
