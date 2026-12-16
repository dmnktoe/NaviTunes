#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// A row of a song list that knows whether its song is currently playing.
struct TrackRowView: View {
    let track: TrackRow
    let session: AppModel.Session
    /// Within an album the track number replaces the cover.
    var number: Int?

    @Environment(AppModel.self) private var app

    var body: some View {
        // Only this row reads the current track: on a change the visible rows recompute,
        // not the whole list.
        TrackLabel(
            track: track, covers: session.covers,
            leading: number.map { .number($0) } ?? .artwork,
            isCurrent: session.playback.track?.id == track.id,
            isDownloaded: isDownloaded
        )
        .opacity(isUnavailable ? 0.4 : 1)
    }

    private var isDownloaded: Bool { session.downloads.isDownloaded(track.id) }

    /// Without the server only downloaded songs can play.
    private var isUnavailable: Bool {
        guard case .offline = app.connection else { return false }
        return !isDownloaded
    }
}

/// The rows of a song list, to be embedded in a `List`. Tapping plays the list from that position.
struct TrackRows: View {
    let rows: [TrackRow]
    let session: AppModel.Session
    /// Show track numbers instead of covers (within an album).
    var numbered = false

    var body: some View {
        // By position rather than by ID: a playlist may contain the same track more than once.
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
    /// Swipe actions and context menu of a song.
    func trackActions(_ track: TrackRow, session: AppModel.Session) -> some View {
        self
            .swipeActions(edge: .leading) {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    session.playback.playNext([track.id])
                }
                .tint(.indigo)
                Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
                    session.playback.enqueue([track.id])
                }
                .tint(.orange)
            }
            .swipeActions(edge: .trailing) {
                Button(track.isStarred ? "Unfavorite" : "Favorite", systemImage: track.isStarred ? "heart.slash" : "heart") {
                    session.content.setStarred(!track.isStarred, for: [track.id])
                }
                .tint(.pink)
            }
            .contextMenu {
                TrackMenu(track: track, session: session)
            }
    }
}

/// What can be done with a song: queue it, rate it, add it to a playlist, go to its album.
struct TrackMenu: View {
    let track: TrackRow
    let session: AppModel.Session

    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            session.playback.playNext([track.id])
        }
        Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
            session.playback.enqueue([track.id])
        }
        Button("Play Similar Songs", systemImage: "sparkles") {
            Task { await session.playSimilar(to: track) }
        }

        Divider()

        Button(
            track.isStarred ? "Remove from Favorites" : "Add to Favorites",
            systemImage: track.isStarred ? "heart.slash" : "heart"
        ) {
            session.content.setStarred(!track.isStarred, for: [track.id])
        }
        Menu("Rating", systemImage: "star") {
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
            Menu("Add to Playlist", systemImage: "text.badge.plus") {
                ForEach(playlists) { playlist in
                    Button(playlist.name) { session.playlists.add([track.id], to: playlist.id) }
                }
            }
        }

        Divider()
        DownloadMenuItems(trackID: track.id, downloads: session.downloads)

        if let navigator {
            Divider()
            if let albumID = track.albumID {
                Button("Go to Album", systemImage: "square.stack") {
                    navigator.show(.album(albumID))
                }
            }
            Button("Go to Artist", systemImage: "music.mic") {
                navigator.show(.artist(key: track.albumArtistKey, name: track.albumArtist))
            }
        }
    }

    private static func ratingTitle(_ stars: Int) -> String {
        stars == 0 ? String(localized: "No Rating") : String(repeating: "★", count: stars)
    }
}

extension Playback {
    /// Plays the tracks in order from the beginning.
    func playInOrder(_ trackIDs: [String]) {
        setShuffled(false)
        play(trackIDs: trackIDs, startAt: 0)
    }

    /// Plays the tracks in random order.
    func playShuffled(_ trackIDs: [String]) {
        setShuffled(true)
        play(trackIDs: trackIDs)
    }
}
#endif
