import LibraryStore
import SwiftData
import SwiftUI

/// Was in der Seitenleiste ausgewählt sein kann.
enum SidebarItem: Hashable {
    case music
    case artists
    case albums
    case genres
    case server
    case smart(SmartList)
    case playlist(String)
}

extension SidebarItem {
    /// Die Auswahl als Text, damit die App sie sich bis zum nächsten Start merken kann.
    var storageKey: String {
        switch self {
        case .music: "music"
        case .artists: "artists"
        case .albums: "albums"
        case .genres: "genres"
        case .server: "server"
        case .smart(let list): "smart:" + list.rawValue
        case .playlist(let id): "playlist:" + id
        }
    }

    init?(storageKey: String) {
        switch storageKey {
        case "music": self = .music
        case "artists": self = .artists
        case "albums": self = .albums
        case "genres": self = .genres
        case "server": self = .server
        default:
            if let list = SmartList(rawValue: String(storageKey.dropFirst("smart:".count))), storageKey.hasPrefix("smart:") {
                self = .smart(list)
            } else if storageKey.hasPrefix("playlist:") {
                self = .playlist(String(storageKey.dropFirst("playlist:".count)))
            } else {
                return nil
            }
        }
    }
}

/// Seitenleiste wie in iTunes: Mediathek, Server (dort standen die Geräte), Wiedergabelisten, darunter
/// das Cover des laufenden Titels.
struct Sidebar: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(AppModel.self) private var app
    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]
    /// Liste, für die gerade nachgefragt wird, ob sie gelöscht werden soll.
    @State private var deleting: PlaylistsModel.Summary?

    private var model: PlaylistsModel { session.playlists }

    private var summaries: [PlaylistsModel.Summary] {
        playlists.map {
            PlaylistsModel.Summary(id: $0.id, name: $0.name, isReadOnly: $0.isReadOnly, trackIDs: $0.trackIDs)
        }
    }

    var body: some View {
        @Bindable var model = session.playlists

        List(selection: $model.selection) {
            Section("Mediathek") {
                Label("Musik", systemImage: "music.note")
                    .tag(SidebarItem.music)
                Label("Interpreten", systemImage: "music.mic")
                    .tag(SidebarItem.artists)
                Label("Alben", systemImage: "square.stack")
                    .tag(SidebarItem.albums)
                Label("Genres", systemImage: "guitars")
                    .tag(SidebarItem.genres)
            }

            Section("Server") {
                HStack(spacing: 6) {
                    Label(session.account.displayName, systemImage: "server.rack")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    serverStatus
                }
                .tag(SidebarItem.server)
            }

            Section {
                // Die intelligenten Listen zuerst, wie in iTunes.
                ForEach(SmartList.allCases) { list in
                    Label(list.title, systemImage: list.systemImage)
                        .badge(smartLists.count(list))
                        .tag(SidebarItem.smart(list))
                        .contextMenu { smartMenu(list) }
                }
                ForEach(model.all) { playlist in
                    PlaylistRow(playlist: playlist, session: session) { deleting = playlist }
                        .badge(session.content.isLoaded ? playlist.trackIDs.count : 0)
                        .tag(SidebarItem.playlist(playlist.id))
                }
            } header: {
                HStack {
                    Text("Wiedergabelisten")
                    Spacer()
                    HeaderAddButton { model.create() }
                        // Bündig über der Zahlenspalte der Zeilen darunter.
                        .padding(.trailing, 14)
                        .accessibilityLabel("Neue Wiedergabeliste")
                        .help("Neue Wiedergabeliste")
                }
            }
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarLabelStyle())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarArtwork(session: session)
                .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        }
        .contextMenu {
            Button("Neue Wiedergabeliste") { model.create() }
        }
        .onChange(of: summaries, initial: true) { _, new in
            model.all = new
            // Die ausgewählte Liste wurde gelöscht, hier oder auf dem Server.
            if case .playlist(let id) = model.selection, !new.contains(where: { $0.id == id }) {
                model.selection = .music
            }
        }
        .confirmationDialog(
            "Wiedergabeliste „\(deleting?.name ?? "")“ löschen?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { playlist in
            Button("Löschen", role: .destructive) { model.delete(playlist.id) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Die Liste wird auch auf dem Server gelöscht. Die Titel bleiben in der Mediathek.")
        }
        .alert(
            "Änderung nicht gespeichert",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
        ) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }

    @ViewBuilder
    private func smartMenu(_ list: SmartList) -> some View {
        let ids = smartLists.trackIDs[list] ?? []
        Button("Wiedergeben") { session.playback.play(trackIDs: ids, startAt: 0) }
            .disabled(ids.isEmpty)
        Button("Als Nächstes spielen") { session.playback.playNext(ids) }
            .disabled(ids.isEmpty)
        Button("Zur Warteschlange hinzufügen") { session.playback.enqueue(ids) }
            .disabled(ids.isEmpty)
    }

    @ViewBuilder
    private var serverStatus: some View {
        if app.isSynchronizing {
            ProgressView()
                .controlSize(.small)
                .help("Mediathek wird abgeglichen")
        } else {
            switch app.connection {
            case .offline:
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.secondary)
                    .help("Server nicht erreichbar")
            case .unauthorized:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("Anmeldung fehlgeschlagen")
            case .online, .unknown:
                EmptyView()
            }
        }
    }
}

/// Eine Wiedergabeliste in der Seitenleiste: umbenennen an Ort und Stelle, Titel darauf ziehen, Kontextmenü.
/// Das Plus in einer Abschnittsüberschrift, wie in der Seitenleiste von Mail: ein schlichtes Zeichen
/// in der Farbe der Überschrift, das unter dem Mauszeiger kräftiger wird.
private struct HeaderAddButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 18, height: 18)
                .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct PlaylistRow: View {
    let playlist: PlaylistsModel.Summary
    let session: AppModel.Session
    let onDelete: () -> Void

    @State private var name = ""
    @State private var isTargeted = false
    @FocusState private var nameFocused: Bool

    private var model: PlaylistsModel { session.playlists }
    private var isRenaming: Bool { model.renaming == playlist.id }

    var body: some View {
        Label {
            if isRenaming {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit { commit() }
                    .onExitCommand { model.renaming = nil }
                    .onChange(of: nameFocused) { _, focused in
                        // Klick woandershin übernimmt den Namen, wie im Finder.
                        if !focused, isRenaming { commit() }
                    }
            } else {
                Text(playlist.name)
                    .lineLimit(1)
            }
        } icon: {
            // Intelligente Listen verwaltet der Server; in iTunes trugen sie ein Zahnrad.
            Image(systemName: playlist.isReadOnly ? "gearshape" : "music.note.list")
        }
        .listRowBackground(
            isTargeted ? RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.25)).padding(.horizontal, 4) : nil
        )
        .onDrop(of: [TrackDrag.contentType], isTargeted: playlist.isReadOnly ? nil : $isTargeted) { _ in
            guard !playlist.isReadOnly, !model.draggedTrackIDs.isEmpty else { return false }
            model.add(model.draggedTrackIDs, to: playlist.id)
            return true
        }
        .contextMenu {
            Button("Wiedergeben") { session.playback.play(trackIDs: known(model.tracks(of: playlist.id)), startAt: 0) }
            Button("Als Nächstes spielen") { session.playback.playNext(known(model.tracks(of: playlist.id))) }
            Button("Zur Warteschlange hinzufügen") { session.playback.enqueue(known(model.tracks(of: playlist.id))) }
            Divider()
            Button("Umbenennen") { model.renaming = playlist.id }
                .disabled(playlist.isReadOnly)
            Button("Löschen …", role: .destructive, action: onDelete)
                .disabled(playlist.isReadOnly)
            Divider()
            Button("Neue Wiedergabeliste") { model.create() }
        }
        .onChange(of: isRenaming, initial: true) { _, renaming in
            guard renaming else { return }
            name = playlist.name
            nameFocused = true
        }
    }

    private func commit() {
        model.rename(playlist.id, to: name)
        model.renaming = nil
    }

    /// Nur Titel, die es in der Mediathek noch gibt.
    private func known(_ ids: [String]) -> [String] {
        session.content.rows(for: ids).map(\.id)
    }
}

/// Unten in der Seitenleiste: das Cover des laufenden Titels, wie das Albumcover-Feld von iTunes.
/// Ein Klick zeigt das Album in der Mediathek. Die Leiste darüber klappt das Feld auf und zu;
/// es fährt dabei wie eine Schublade aus dem unteren Fensterrand heraus und wieder hinein.
private struct SidebarArtwork: View {
    let session: AppModel.Session

    @AppStorage("sidebarArtworkExpanded") private var isExpanded = true
    /// Breite der Seitenleiste: So hoch ist das aufgeklappte (quadratische) Cover.
    @State private var width: CGFloat = 266

    var body: some View {
        if let track = session.playback.track {
            VStack(spacing: 0) {
                Divider()
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .foregroundStyle(.secondary)
                        Text("Jetzt läuft")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 24)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // Deckend wie eine Leiste: Die Liste rollt darunter durch und darf nicht durchscheinen.
                .background(.bar)
                .allowsWindowActivationEvents(true)
                .help(isExpanded ? "Cover ausblenden" : "Cover einblenden")
                .accessibilityLabel(isExpanded ? "Cover ausblenden" : "Cover einblenden")

                // Das Cover bleibt immer da und hängt oben an der Leiste; nur die sichtbare Höhe ändert sich.
                // So gleitet es mit der Leiste nach oben und unten, statt ein- und auszublenden.
                Button {
                    session.playlists.reveal = BrowserSelection(albumID: track.albumID)
                    session.playlists.selection = .music
                } label: {
                    // Bündig über die ganze Breite, ohne Rahmen und Schatten.
                    NowPlayingCover(id: track.coverArt, covers: session.covers)
                        .frame(width: width, height: width)
                }
                .buttonStyle(.plain)
                .allowsWindowActivationEvents(true)
                .help("\(track.album) anzeigen")
                .accessibilityLabel("Cover von \(track.album). Album anzeigen")
                .frame(height: isExpanded ? width : 0, alignment: .top)
                .clipped()
                .allowsHitTesting(isExpanded)
                .accessibilityHidden(!isExpanded)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // An den Wert gebunden statt an den Klick: Die Einstellung meldet ihre Änderung erst nach
            // dem Klick, und `withAnimation` um den Klick herum bliebe deshalb ohne Wirkung.
            .animation(.smooth(duration: 0.38), value: isExpanded)
            .transition(.opacity)
        }
    }
}

/// Das große Cover des laufenden Titels. Wechselt der Titel, blendet das neue Cover weich über das alte
/// und kommt dabei aus leichter Vergrößerung und Unschärfe zur Ruhe.
struct NowPlayingCover: View {
    let id: String?
    let covers: CoverArtCache

    private struct Shown: Equatable {
        let id: String
        let image: CGImage
        /// Zählt hoch, damit das neue Cover immer über dem alten liegt.
        let order: Int
    }

    @State private var shown: Shown?
    @State private var order = 0

    private static let blend = 0.55

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                }
            if let shown {
                Image(decorative: shown.image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
                    .id(shown.id)
                    .zIndex(Double(shown.order))
                    // Das alte Cover bleibt deckend liegen, bis das neue ganz da ist. Sonst schiene
                    // mitten im Wechsel der Platzhalter durch.
                    .transition(.asymmetric(
                        insertion: CoverArrival.transition,
                        removal: .opacity.animation(.linear(duration: 0.01).delay(Self.blend))
                    ))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: id) {
            guard let id else {
                withAnimation(.smooth(duration: 0.4)) { shown = nil }
                return
            }
            guard shown?.id != id else { return }
            // Erst laden, dann überblenden: so blitzt zwischen zwei Covern kein Platzhalter auf.
            let image: CGImage?
            if let cached = covers.cachedImage(id: id, size: .large) {
                image = cached
            } else {
                image = try? await covers.image(id: id, size: .large)
            }
            guard !Task.isCancelled else { return }
            order += 1
            withAnimation(.smooth(duration: Self.blend)) {
                shown = image.map { Shown(id: id, image: $0, order: order) }
            }
        }
    }
}

/// Wie ein neues Cover erscheint: aus leichter Vergrößerung und Unschärfe.
struct CoverArrival: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .scaleEffect(1.12 - 0.12 * progress)
            .blur(radius: 14 * (1 - progress))
    }

    static var transition: AnyTransition {
        .modifier(active: CoverArrival(progress: 0), identity: CoverArrival(progress: 1))
    }
}

/// Seitenleisten-Symbole einen Hauch kleiner als der Systemstandard, damit die Namen vorne stehen.
private struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.scaleEffect(0.86)
        }
    }
}
