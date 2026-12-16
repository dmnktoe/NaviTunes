import LibraryStore
import SwiftUI

/// Die in der Titelliste ausgewählten Titel, für das Kontextmenü und das Menü „Titel“.
struct TrackMenuContext {
    var ids: Set<TrackRow.ID>
    /// Die Auswahl in der Reihenfolge der Liste.
    var ordered: () -> [String]
    var content: LibraryContent
    var playlists: PlaylistsModel
    var reveal: (BrowserSelection) -> Void
    var playback: Playback
    /// Spielt die Auswahl so, wie es die Liste bei „Wiedergeben“ tut.
    var play: () -> Void
    /// Schiebt die Auswahl in einer Wiedergabeliste um einen Platz (−1 nach oben, +1 nach unten).
    var move: ((Int) -> Void)?
}

extension FocusedValues {
    @Entry var trackMenu: TrackMenuContext?
}

/// Abspielen, Bewertung, Favorit und „anzeigen“ für die ausgewählten Titel. Ohne Auswahl sind die Einträge ausgegraut.
struct TrackMenuItems: View {
    let context: TrackMenuContext?

    var body: some View {
        let rows = context.map { $0.content.rows(for: $0.ids) } ?? []
        let trackIDs = rows.map(\.id)
        let commonRating = Set(rows.map(\.rating)).count == 1 ? rows[0].rating : nil
        let allStarred = !rows.isEmpty && rows.allSatisfy(\.isStarred)
        let single = rows.count == 1 ? rows.first : nil

        Button("Wiedergeben") { context?.play() }
            .disabled(rows.isEmpty)
        Button("Als Nächstes spielen") { context?.playback.playNext(context?.ordered() ?? []) }
            .disabled(rows.isEmpty)
        Button("Zur Warteschlange hinzufügen") { context?.playback.enqueue(context?.ordered() ?? []) }
            .disabled(rows.isEmpty)
        let lists = context?.playlists.editable ?? []
        Menu("Zur Wiedergabeliste hinzufügen") {
            Button("Neue Wiedergabeliste") { context?.playlists.create(trackIDs: context?.ordered() ?? []) }
            Divider()
            ForEach(lists) { list in
                Button(list.name) { context?.playlists.add(context?.ordered() ?? [], to: list.id) }
            }
        }
        .disabled(rows.isEmpty)
        // Umsortieren ohne Maus; mit der Maus genügt Ziehen.
        Button("In der Liste nach oben") { context?.move?(-1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)
        Button("In der Liste nach unten") { context?.move?(1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)

        Divider()

        Menu("Bewertung") {
            ForEach(Array(stride(from: 5, through: 0, by: -1)), id: \.self) { value in
                Toggle(
                    value == 0 ? "Keine" : String(repeating: "★", count: value),
                    isOn: Binding(get: { commonRating == value }, set: { _ in context?.content.setRating(value, for: trackIDs) })
                )
            }
        }
        .disabled(rows.isEmpty)

        Button(allStarred ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") {
            context?.content.setStarred(!allStarred, for: trackIDs)
        }
        .disabled(rows.isEmpty)

        Divider()

        Button("Album anzeigen") {
            if let single { context?.reveal(BrowserSelection(artistKey: single.albumArtistKey, albumID: single.albumID)) }
        }
        .disabled(single?.albumID == nil)

        Button("Interpret anzeigen") {
            if let single { context?.reveal(BrowserSelection(artistKey: single.albumArtistKey)) }
        }
        .disabled(single == nil)
    }
}

/// „Neue Wiedergabeliste“ im Menü „Ablage“. Ein zweites Hauptfenster gibt es nicht, also auch kein „Neues Fenster“.
struct PlaylistCommands: Commands {
    let app: AppModel
    @FocusedValue(\.trackMenu) private var context

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neue Wiedergabeliste") { app.session?.playlists.create() }
                .keyboardShortcut("n")
                .disabled(app.session == nil)
            Button("Neue Wiedergabeliste aus Auswahl") {
                app.session?.playlists.create(trackIDs: context?.ordered() ?? [])
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(context?.ids.isEmpty ?? true)
        }
    }
}

/// Das Menü „Titel“ in der Menüleiste.
struct TrackCommands: Commands {
    @FocusedValue(\.trackMenu) private var context

    var body: some Commands {
        CommandMenu("Titel") {
            TrackMenuItems(context: context)
        }
    }
}

extension TrackSortField {
    /// Name der Spalte, im Tabellenkopf und im Menü „Sortieren nach“.
    var title: String {
        switch self {
        case .title: "Titel"
        case .artist: "Interpret"
        case .album: "Album"
        case .albumArtist: "Albuminterpret"
        case .genre: "Genre"
        case .year: "Jahr"
        case .trackNumber: "Titelnr."
        case .duration: "Dauer"
        case .rating: "Bewertung"
        case .favorite: "Favorit"
        case .playCount: "Wiedergaben"
        case .dateAdded: "Hinzugefügt"
        case .lastPlayed: "Zuletzt gespielt"
        case .bitRate: "Bitrate"
        case .format: "Format"
        case .size: "Größe"
        }
    }

    /// Reihenfolge im Menü: wie die Spalten der Titelliste.
    static let menuOrder: [TrackSortField] = [
        .title, .duration, .artist, .album, .genre, .rating, .playCount,
        .favorite, .year, .trackNumber, .albumArtist, .dateAdded, .lastPlayed, .bitRate, .format, .size,
    ]
}
