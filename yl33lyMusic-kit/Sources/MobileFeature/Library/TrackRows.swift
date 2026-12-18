#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct TrackRowView: View {
    let track: TrackRow
    let session: AppModel.Session
    var number: Int?

    @Environment(AppModel.self) private var app
    @Environment(\.showsRowSeparators) private var showsSeparators

    var body: some View {
        TrackLabel(
            track: track, covers: session.covers,
            leading: number.map { .number($0) } ?? .artwork,
            isCurrent: session.playback.track?.id == track.id,
            isDownloaded: isDownloaded
        ) {
            Menu {
                TrackMenu(track: track, session: session)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: Self.menuSize, height: Self.menuSize)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(Text("More"))
        }
        .opacity(isUnavailable ? 0.4 : 1)
        .listRowSeparator(showsSeparators ? .automatic : .hidden)
    }

    private var isDownloaded: Bool { session.downloads.isDownloaded(track.id) }

    private static let menuSize: CGFloat = 32

    private var isUnavailable: Bool {
        guard case .offline = app.connection else { return false }
        return !isDownloaded
    }
}

struct TrackRows: View {
    let rows: [TrackRow]
    let session: AppModel.Session
    var numbered = false
    var queue: [TrackRow]?
    var offset = 0

    var body: some View {
        ForEach(rows.indices, id: \.self) { index in
            let track = rows[index]
            Button {
                session.playback.play(trackIDs: (queue ?? rows).map(\.id), startAt: offset + index)
            } label: {
                TrackRowView(track: track, session: session, number: numbered ? track.trackNumber : nil)
            }
            .buttonStyle(.plain)
            .trackActions(track, session: session)
        }
    }
}

extension View {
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
                .tint(Palette.favorite)
            }
            .contextMenu {
                TrackMenu(track: track, session: session)
            }
    }
}

struct TrackMenu: View {
    let track: TrackRow
    let session: AppModel.Session

    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(SongInfoPresenter.self) private var songInfo: SongInfoPresenter?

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

        if let songInfo {
            Button("Song Info", systemImage: "info.circle") {
                songInfo.show(track.id)
            }
        }

        if let navigator {
            Divider()
            if let albumID = track.albumID {
                Button {
                    navigator.show(.album(albumID))
                } label: {
                    Label { Text("Go to Album") } icon: { MenuIcon.album(cover: track.coverArt, in: session) }
                }
            }
            let artists = track.linkedArtists
            if artists.count > 1 {
                Menu("Go to Artist", systemImage: "music.mic") {
                    ForEach(artists) { artist in
                        Button {
                            navigator.show(.artist(key: artist.key, name: artist.name))
                        } label: {
                            Label { Text(verbatim: artist.name) } icon: { MenuIcon.artist(artist, in: session) }
                        }
                    }
                }
            } else if let artist = artists.first {
                Button {
                    navigator.show(.artist(key: artist.key, name: artist.name))
                } label: {
                    Label { Text("Go to Artist") } icon: { MenuIcon.artist(artist, in: session) }
                }
            }
        }
    }

    private static func ratingTitle(_ stars: Int) -> String {
        stars == 0 ? String(localized: "No Rating") : String(repeating: "★", count: stars)
    }
}

extension Playback {
    func playInOrder(_ trackIDs: [String]) {
        setShuffled(false)
        play(trackIDs: trackIDs, startAt: 0)
    }

    func playShuffled(_ trackIDs: [String]) {
        setShuffled(true)
        play(trackIDs: trackIDs)
    }
}
#endif

