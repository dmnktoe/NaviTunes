import LibraryStore
import NaviTunesUI
import SwiftUI

/// Eine Zeile einer Titelliste, die weiß, ob ihr Titel gerade läuft.
struct TrackRowView: View {
    let track: TrackRow
    let session: AppModel.Session
    /// In einem Album steht statt des Covers die Titelnummer.
    var number: Int?

    var body: some View {
        // Nur diese Zeile liest den laufenden Titel: Bei einem Wechsel rechnen die sichtbaren Zeilen neu,
        // nicht die ganze Liste.
        TrackLabel(
            track: track, covers: session.covers,
            leading: number.map { .number($0) } ?? .artwork,
            isCurrent: session.playback.track?.id == track.id
        )
    }
}

/// Die Zeilen einer Titelliste, einzubetten in eine `List`. Tippen spielt die Liste ab dieser Stelle.
struct TrackRows: View {
    let rows: [TrackRow]
    let session: AppModel.Session
    /// Titelnummern statt Cover zeigen (innerhalb eines Albums).
    var numbered = false

    var body: some View {
        // Über die Stelle statt über die ID: Eine Wiedergabeliste darf denselben Titel mehrfach enthalten.
        ForEach(rows.indices, id: \.self) { index in
            let track = rows[index]
            Button {
                session.playback.play(trackIDs: rows.map(\.id), startAt: index)
            } label: {
                TrackRowView(track: track, session: session, number: numbered ? track.trackNumber : nil)
            }
            .buttonStyle(.plain)
            .trackActions(track, session: session)
        }
    }
}

extension View {
    /// Wischgesten und Kontextmenü eines Titels.
    func trackActions(_ track: TrackRow, session: AppModel.Session) -> some View {
        self
            .swipeActions(edge: .leading) {
                Button("Als Nächstes", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    session.playback.playNext([track.id])
                }
                .tint(.indigo)
                Button("Einreihen", systemImage: "text.line.last.and.arrowtriangle.forward") {
                    session.playback.enqueue([track.id])
                }
                .tint(.orange)
            }
            .swipeActions(edge: .trailing) {
                Button(track.isStarred ? "Kein Favorit" : "Favorit", systemImage: track.isStarred ? "heart.slash" : "heart") {
                    session.content.setStarred(!track.isStarred, for: [track.id])
                }
                .tint(.pink)
            }
            .contextMenu {
                TrackMenu(track: track, session: session)
            }
    }
}

/// Was sich mit einem Titel tun lässt: einreihen, bewerten, in eine Wiedergabeliste legen, zum Album springen.
struct TrackMenu: View {
    let track: TrackRow
    let session: AppModel.Session

    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        Button("Als Nächstes spielen", systemImage: "text.line.first.and.arrowtriangle.forward") {
            session.playback.playNext([track.id])
        }
        Button("Zur Warteschlange hinzufügen", systemImage: "text.line.last.and.arrowtriangle.forward") {
            session.playback.enqueue([track.id])
        }

        Divider()

        Button(
            track.isStarred ? "Favorit entfernen" : "Als Favorit markieren",
            systemImage: track.isStarred ? "heart.slash" : "heart"
        ) {
            session.content.setStarred(!track.isStarred, for: [track.id])
        }
        Menu("Bewertung", systemImage: "star") {
            ForEach([5, 4, 3, 2, 1, 0], id: \.self) { stars in
                Button {
                    session.content.setRating(stars, for: [track.id])
                } label: {
                    if track.rating == stars {
                        Label(Self.ratingTitle(stars), systemImage: "checkmark")
                    } else {
                        Text(Self.ratingTitle(stars))
                    }
                }
            }
        }

        let playlists = session.playlists.editable
        if !playlists.isEmpty {
            Menu("Zu Wiedergabeliste hinzufügen", systemImage: "text.badge.plus") {
                ForEach(playlists) { playlist in
                    Button(playlist.name) { session.playlists.add([track.id], to: playlist.id) }
                }
            }
        }

        if let navigator {
            Divider()
            if let albumID = track.albumID {
                Button("Album anzeigen", systemImage: "square.stack") {
                    navigator.show(.album(albumID))
                }
            }
            Button("Interpret anzeigen", systemImage: "music.mic") {
                navigator.show(.artist(key: track.albumArtistKey, name: track.albumArtist))
            }
        }
    }

    private static func ratingTitle(_ stars: Int) -> String {
        stars == 0 ? "Keine Bewertung" : String(repeating: "★", count: stars)
    }
}

extension Playback {
    /// Spielt die Titel der Reihe nach von vorn.
    func playInOrder(_ trackIDs: [String]) {
        setShuffled(false)
        play(trackIDs: trackIDs, startAt: 0)
    }

    /// Spielt die Titel in zufälliger Reihenfolge.
    func playShuffled(_ trackIDs: [String]) {
        setShuffled(true)
        play(trackIDs: trackIDs)
    }
}
