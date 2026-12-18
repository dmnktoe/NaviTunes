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
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Home")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .unredacted()
                summary
            }
            .padding(.bottom, Self.headerGap - Self.sectionSpacing)
            continueListening
            albumShelf("Recently Played", albums: Array(played.dropFirst()), rows: 1)
            albumShelf("Recently Added", albums: recent, rows: 2)
            playlistShelf
            smartShelf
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
            CoverHeroCard(
                eyebrow: String(localized: "Continue Listening"), title: Self.placeholderAlbum, subtitle: Self.placeholderArtist,
                coverID: nil, covers: session.covers
            )
        } else if let album = played.first {
            Button {
                pages.open(.album(album.id))
            } label: {
                CoverHeroCard(
                    eyebrow: String(localized: "Continue Listening"),
                    title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                    subtitle: album.artist, coverID: album.coverArt, covers: session.covers,
                    openTitle: { pages.open(.album(album.id)) },
                    openSubtitle: { pages.open(.artist(album.artistKey)) }
                )
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                Button {
                    PagePlayback.play(playback.albumTrackIDs(album.id), with: playback)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: Self.playGlyph, weight: .bold))
                        .foregroundStyle(album.coverArt == nil ? Color.white : Color.black)
                        .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .regular.tint(album.coverArt == nil ? Palette.accent : .white.opacity(CoverHeroCard.playTint)).interactive(),
                    in: .circle
                )
                .padding(.trailing, CoverHeroCard.playTrailing)
                .accessibilityLabel(Text("Play \(album.name)"))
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
                        .buttonStyle(.accentLink)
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
        Text(verbatim: librarySentence.isEmpty ? Self.placeholderSentence : librarySentence.replacingOccurrences(of: "\n", with: " "))
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .opacity(librarySentence.isEmpty && !isPlaceholder ? 0 : 1)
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
    private static let headerGap: CGFloat = Spacing.xl
    private static let placeholderSentence = "000 artists, 000 albums and 000 songs on server"
    private static let minimumColumns = 2
    private static let smartColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 320), spacing: Spacing.m, alignment: .top)
    ]
    private static let placeholderArtist = "Artist Name"
    private static let placeholderAlbum = "Album Title"
    private static let playGlyph: CGFloat = 20
}

private struct HomeTileSkeleton: View {
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: Self.titles[index % Self.titles.count])
                    .font(AlbumNameLinks.titleFont)
                Text(verbatim: Self.artists[index % Self.artists.count])
                    .font(AlbumNameLinks.artistFont)
            }
            .lineLimit(1)
        }
        .accessibilityHidden(true)
    }

    private static let titles = ["Album Title", "A Longer Album Title", "Record", "Another Album", "EP", "Title Here"]
    private static let artists = ["Artist Name", "Artist", "Another Artist", "Band Name"]
}
#endif
