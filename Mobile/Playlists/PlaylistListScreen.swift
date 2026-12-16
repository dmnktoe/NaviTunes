import DesignTokens
import NaviTunesUI
import SwiftUI

/// Alle Wiedergabelisten des Servers. Eigene lassen sich anlegen, umbenennen und löschen.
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
                            Text(Formats.count(playlists.tracks(of: playlist.id).count, one: "Titel", many: "Titel"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: playlist.isReadOnly ? "gearshape" : "music.note.list")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !playlist.isReadOnly {
                        Button("Löschen", systemImage: "trash") { deleting = playlist }
                            .tint(.red)
                        Button("Umbenennen", systemImage: "pencil") { beginRenaming(playlist) }
                    }
                }
                .contextMenu {
                    let ids = playlists.tracks(of: playlist.id)
                    Button("Wiedergeben", systemImage: "play") { session.playback.playInOrder(ids) }
                    Button("Zufällig", systemImage: "shuffle") { session.playback.playShuffled(ids) }
                    if !playlist.isReadOnly {
                        Divider()
                        Button("Umbenennen", systemImage: "pencil") { beginRenaming(playlist) }
                        Button("Löschen", systemImage: "trash", role: .destructive) { deleting = playlist }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Wiedergabelisten")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Neue Wiedergabeliste", systemImage: "plus") { playlists.create() }
            }
        }
        .overlay {
            if playlists.all.isEmpty {
                ContentUnavailableView(
                    "Keine Wiedergabelisten", systemImage: "music.note.list",
                    description: Text("Tippe auf das Plus, um eine anzulegen.")
                )
            }
        }
        // Eine neue Liste meldet sich zum Benennen, sobald der Server sie angelegt hat.
        .onChange(of: playlists.renaming) { _, id in
            guard let id else { return }
            playlists.renaming = nil
            newName = playlists.all.first { $0.id == id }?.name ?? PlaylistsModel.untitled
            renamingID = id
        }
        .alert(
            "Name der Wiedergabeliste",
            isPresented: Binding(get: { renamingID != nil }, set: { if !$0 { renamingID = nil } })
        ) {
            TextField("Name", text: $newName)
            Button("Sichern") {
                if let renamingID { playlists.rename(renamingID, to: newName) }
                renamingID = nil
            }
            Button("Abbrechen", role: .cancel) { renamingID = nil }
        }
        .confirmationDialog(
            "„\(deleting?.name ?? "")“ löschen?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Wiedergabeliste löschen", role: .destructive) {
                if let deleting { playlists.delete(deleting.id) }
                deleting = nil
            }
            Button("Abbrechen", role: .cancel) { deleting = nil }
        } message: {
            Text("Die Liste verschwindet auch vom Server. Die Titel selbst bleiben in der Mediathek.")
        }
    }

    private func beginRenaming(_ playlist: PlaylistsModel.Summary) {
        newName = playlist.name
        renamingID = playlist.id
    }
}
