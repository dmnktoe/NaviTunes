#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct HomeView: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    @State private var recent: [AlbumRow] = []
    @State private var played: [AlbumRow] = []
    @State private var artistCount = 0
    @State private var isArranged = false
    @State private var width: CGFloat = 0

    private var content: LibraryContent { session.content }
    private var playlists: PlaylistsModel { session.playlists }
    private var playback: Playback { session.playback }
    private var isPlaceholder: Bool { content.loadError == nil && !(content.isLoaded && isArranged) }

    var body: some View {
        ScrollView {
            if content.isLoaded, isArranged, content.tracks.isEmpty {
                ContentUnavailableView(
                    "No Music Yet", systemImage: "music.note.house",
                    description: Text("No songs were found on the server.")
                )
                .containerRelativeFrame(.vertical)
            } else {
                sections
            }
        }
        .scrollDisabled(isPlaceholder)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status)
        }
        .task(id: content.revision) {
            let isLoaded = content.isLoaded
            let added = await HomeShelves.recentlyAdded(content.albums)
            let recentlyPlayed = await HomeShelves.recentlyPlayed(tracks: content.tracks, albums: content.albums)
            guard !Task.isCancelled else { return }
            recent = added
            played = recentlyPlayed
            artistCount = content.browser.artists(genre: nil).count
            if isLoaded { isArranged = true }
        }
        .overlay {
            if !content.isLoaded, let error = content.loadError {
                ContentUnavailableView("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
            }
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            Text("Home")
                .font(.largeTitle.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .unredacted()
            continueListening
            albumShelf("Recently Played", albums: Array(played.dropFirst()), rows: 1)
            albumShelf("Recently Added", albums: recent, rows: 2)
            playlistShelf
            smartShelf
            summary
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.xl)
        .redacted(reason: isPlaceholder ? .placeholder : [])
        .disabled(isPlaceholder)
        .skeletonShimmer(isActive: isPlaceholder)
    }

    // MARK: - Continue listening

    @ViewBuilder
    private var continueListening: some View {
        if isPlaceholder {
            HomeContinueCard(title: Self.placeholderAlbum, artist: Self.placeholderArtist, coverID: nil, covers: session.covers)
        } else if let album = played.first {
            Button {
                pages.open(.album(album.id))
            } label: {
                HomeContinueCard(
                    title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                    artist: album.artist, coverID: album.coverArt, covers: session.covers
                )
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                CoverPlayButton(String(localized: "Play \(album.name)"), diameter: CoverPlayButton.large) {
                    PagePlayback.play(playback.albumTrackIDs(album.id), with: playback)
                }
                .padding(.trailing, Spacing.xl)
                .help(Text("Play \(album.name)"))
            }
            .contextMenu { albumMenu(album) }
        }
    }

    // MARK: - Shelves

    @ViewBuilder
    private func albumShelf(_ title: LocalizedStringKey, albums: [AlbumRow], rows: Int) -> some View {
        if isPlaceholder || !albums.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header(title)
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                    if isPlaceholder {
                        ForEach(0..<columns.count * rows, id: \.self) { index in
                            HomeTileSkeleton(index: index)
                        }
                    } else {
                        ForEach(albums.prefix(columns.count * rows)) { album in
                            AlbumTileButton(album: album, session: session, pages: pages)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playlistShelf: some View {
        if !isPlaceholder, !playlists.all.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header("Playlists") {
                    Button("Show All") { playlists.selection = .playlists }
                        .buttonStyle(.link)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                    ForEach(playlists.all.prefix(columns.count)) { playlist in
                        playlistCard(playlist)
                    }
                }
            }
        }
    }

    private func playlistCard(_ playlist: PlaylistsModel.Summary) -> some View {
        let ids = playlists.tracks(of: playlist.id)
        return PlaylistCard(
            name: playlist.name,
            detail: songCount(ids.count),
            coverIDs: PlaylistArtwork.coverIDs(of: content.rows(for: ids)),
            isReadOnly: playlist.isReadOnly,
            isKept: session.downloads.isKept(playlist: playlist.id),
            covers: session.covers,
            open: { playlists.selection = .playlist(playlist.id) },
            play: ids.isEmpty ? nil : { playback.play(trackIDs: ids, startAt: 0) }
        )
        .contextMenu {
            Button("Play") { playback.play(trackIDs: ids, startAt: 0) }
            Button("Shuffle") { playback.playShuffled(ids) }
            Button("Play Next") { playback.playNext(ids) }
            Button("Add to Up Next") { playback.enqueue(ids) }
        }
    }

    @ViewBuilder
    private var smartShelf: some View {
        if !isPlaceholder {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header("Smart Playlists")
                LazyVGrid(columns: Self.smartColumns, alignment: .leading, spacing: Spacing.m) {
                    ForEach(SmartList.allCases) { list in
                        Button {
                            playlists.selection = .smart(list)
                        } label: {
                            SmartPlaylistCard(title: list.title, detail: songCount(smartLists.count(list)), systemImage: list.systemImage)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if !isPlaceholder, !librarySentence.isEmpty {
            Text(verbatim: librarySentence)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Pieces

    private func header(_ title: LocalizedStringKey) -> some View {
        header(title) { EmptyView() }
    }

    private func header(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.m)
            trailing()
        }
    }

    @ViewBuilder
    private func albumMenu(_ album: AlbumRow) -> some View {
        let ids = playback.albumTrackIDs(album.id)
        Button("Play") { PagePlayback.play(ids, with: playback) }
        Button("Shuffle") { PagePlayback.shuffle(ids, with: playback) }
        Button("Play Next") { playback.playNext(ids) }
        Button("Add to Up Next") { playback.enqueue(ids) }
        Divider()
        Button("Show Artist") { pages.open(.artist(album.artistKey)) }
    }

    private var columns: [GridItem] {
        let available = width - Spacing.xl * 2
        let count = max(Self.minimumColumns, Int((available + Spacing.xl) / (CoverMetric.tileMinimum + Spacing.xl)))
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.xl, alignment: .top), count: count)
    }

    private func songCount(_ count: Int) -> String {
        Formats.count(count, one: String(localized: "song"), many: String(localized: "songs"))
    }

    private var status: String {
        if let progress = app.syncProgress { return progress.label }
        guard content.isLoaded else { return String(localized: "Loading Library…") }
        return Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize)
    }

    private var librarySentence: String {
        guard artistCount > 0 else { return "" }
        let artists = artistCount == 1 ? String(localized: "1 artist") : String(localized: "\(artistCount.formatted()) artists")
        let albums = content.albums.count == 1 ? String(localized: "1 album") : String(localized: "\(content.albums.count.formatted()) albums")
        let songs = content.tracks.count == 1 ? String(localized: "1 song") : String(localized: "\(content.tracks.count.formatted()) songs")
        let server = app.accountList.title(for: session.account)
        return String(localized: "\(artists), \(albums) and \(songs)\non \(server)")
    }

    private static let sectionSpacing: CGFloat = Spacing.xxl + Spacing.s
    private static let minimumColumns = 2
    private static let smartColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 320), spacing: Spacing.m, alignment: .top)
    ]
    private static let placeholderArtist = "Artist Name"
    private static let placeholderAlbum = "Album Title"
}

private struct HomeContinueCard: View {
    let title: String
    let artist: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
        HStack(spacing: Spacing.xl) {
            CoverView(id: coverID, size: .grid, covers: covers)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Continue Listening")
                    .font(.callout.weight(.semibold))
                    .opacity(Self.secondaryOpacity)
                Text(verbatim: title)
                    .font(.title.weight(.bold))
                    .lineLimit(2)
                Text(verbatim: artist)
                    .font(.title3.weight(.medium))
                    .opacity(Self.secondaryOpacity)
                    .lineLimit(1)
            }
            .padding(.trailing, Self.playInset)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Color.accentColor
                GeometryReader { proxy in
                    let side = max(proxy.size.width, proxy.size.height)
                    CoverView(id: coverID, size: .grid, covers: covers)
                        .frame(width: side, height: side)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .blur(radius: Self.backdropBlur)
                Color.black.opacity(Self.scrimOpacity)
            }
        }
        .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
        .elevation(.tile)
        .contentShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private static let coverSide: CGFloat = 148
    private static let playInset: CGFloat = CoverPlayButton.large + Spacing.xl * 2
    private static let backdropBlur: CGFloat = 60
    private static let scrimOpacity = 0.3
    private static let secondaryOpacity = 0.8
}

private struct HomeTileSkeleton: View {
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: Self.titles[index % Self.titles.count])
                    .font(.callout.weight(.semibold))
                Text(verbatim: Self.artists[index % Self.artists.count])
                    .font(.callout)
            }
            .lineLimit(1)
        }
        .accessibilityHidden(true)
    }

    private static let titles = ["Album Title", "A Longer Album Title", "Record", "Another Album", "EP", "Title Here"]
    private static let artists = ["Artist Name", "Artist", "Another Artist", "Band Name"]
}
#endif
