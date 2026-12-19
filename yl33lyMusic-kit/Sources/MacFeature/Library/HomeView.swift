#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

@Observable
final class HomeArrangement {
    private(set) var recent: [AlbumRow] = []
    private(set) var played: [AlbumRow] = []
    private(set) var artistCount = 0
    private(set) var favorites = FavoritesArrangement()
    private(set) var mix = DailyMix()
    private(set) var decades: [Decade] = []
    private(set) var spotlight: [SpotlightArtist] = []
    private var arrangedRevision: Int?
    private var arrangedDay: Date?

    var isArranged: Bool { arrangedRevision != nil }

    func update(from content: LibraryContent) async {
        guard content.isLoaded else { return }
        let revision = content.revision
        let today = Calendar.current.startOfDay(for: Date())
        guard revision != arrangedRevision || today != arrangedDay else { return }
        let added = await HomeShelves.recentlyAdded(content.albums)
        let recentlyPlayed = await HomeShelves.recentlyPlayed(
            tracks: content.tracks, albums: content.albums, since: content.historyStart
        )
        let starred = await FavoritesArrangement.arrange(content.tracks, order: .dateStarred)
        let daily = await DailyMix.make(from: content.tracks)
        let byDecade = await Decade.arrange(content.tracks)
        let artists = await SpotlightArtist.pick(from: content.tracks)
        guard !Task.isCancelled, revision == content.revision else { return }
        recent = added
        played = recentlyPlayed
        favorites = starred
        mix = daily
        decades = byDecade
        spotlight = artists
        artistCount = content.browser.artists(genre: nil).count
        arrangedRevision = revision
        arrangedDay = today
    }
}

struct HomeView: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    let home: HomeArrangement
    let liveWidth: LiveWidth

    private var content: LibraryContent { session.content }
    private var playlists: PlaylistsModel { session.playlists }
    private var playback: Playback { session.playback }
    private var isPlaceholder: Bool { content.loadError == nil && !(content.isLoaded && home.isArranged) }

    var body: some View {
        ScrollView {
            Group {
                if content.isLoaded, home.isArranged, content.tracks.isEmpty {
                    ContentUnavailableView(
                        "No Music Yet", systemImage: "music.note.house",
                        description: Text("No songs were found on the server.")
                    )
                    .containerRelativeFrame(.vertical)
                } else {
                    sections
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OverlayScroller())
        }
        .scrollDisabled(isPlaceholder)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status)
        }
        .task(id: content.revision) {
            await home.update(from: content)
        }
        .overlay {
            if !content.isLoaded, let error = content.loadError {
                ContentUnavailableView("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
            }
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Home")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .unredacted()
                summary
            }
            .padding(.bottom, Self.headerGap - Self.sectionSpacing)
            continueListening
            albumShelf("Recently Played", albums: Array(home.played.dropFirst()), rows: 1)
            FavoritesBand(session: session, favorites: home.favorites, isPlaceholder: isPlaceholder) {
                playlists.selection = .smart(.favorites)
            }
            albumShelf("Recently Added", albums: home.recent, rows: 2)
            mixOfTheDay
            playlistShelf
            smartShelf
            artistSpotlight
            decadeShelf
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
        } else if let album = home.played.first {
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
            .pointerStyle(.link)
            .overlay(alignment: .trailing) {
                heroPlayButton(name: album.name, isTinted: album.coverArt != nil) {
                    PagePlayback.play(playback.albumTrackIDs(album.id), with: playback)
                }
            }
            .symbolContextMenu { albumMenu(album) }
        }
    }

    private func heroPlayButton(name: String, isTinted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: Self.playGlyph, weight: .bold))
                .foregroundStyle(isTinted ? Color.black : Color.white)
                .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .glassEffect(
            .regular.tint(isTinted ? Color.white.opacity(CoverHeroCard.playTint) : Palette.accent).interactive(),
            in: .circle
        )
        .padding(.trailing, CoverHeroCard.playTrailing)
        .accessibilityLabel(Text("Play \(name)"))
        .help(Text("Play \(name)"))
    }

    // MARK: - Artist spotlight

    @ViewBuilder
    private var artistSpotlight: some View {
        if isPlaceholder || home.spotlight.count >= Self.minimumSpotlight {
            ArtistSpotlightShelf(
                session: session, artists: home.spotlight, isPlaceholder: isPlaceholder, columns: spotlightColumns, pages: pages
            )
        }
    }

    private var spotlightColumns: Int {
        min(liveWidth.homeColumns.spotlight, isPlaceholder ? Self.minimumColumns : max(home.spotlight.count, 1))
    }

    // MARK: - Mix of the day

    @ViewBuilder
    private var mixOfTheDay: some View {
        if !isPlaceholder, !home.mix.trackIDs.isEmpty {
            let isCurrent = playback.isPlaying(from: home.mix.trackIDs)
            DailyMixPoster(
                eyebrow: String(localized: "Mix of the Day"),
                title: home.mix.title,
                detail: mixSummary,
                date: .now,
                coverIDs: home.mix.coverIDs,
                covers: session.covers,
                isPlaying: isCurrent && playback.isPlaying,
                cornerRadius: Self.mixRadius,
                play: {
                    if isCurrent { playback.togglePlayPause() } else { PagePlayback.play(home.mix.trackIDs, with: playback) }
                },
                shuffle: { PagePlayback.shuffle(home.mix.trackIDs, with: playback) },
                open: { pages.open(.dailyMix) }
            )
            .frame(height: Self.mixHeight)
            .symbolContextMenu { trackMenu(home.mix.trackIDs) }
        }
    }

    private var mixSummary: String {
        [songCount(home.mix.trackIDs.count), Formats.totalDuration(seconds: home.mix.duration)].joined(separator: " · ")
    }

    // MARK: - Decades

    @ViewBuilder
    private var decadeShelf: some View {
        if isPlaceholder || home.decades.count >= Self.minimumDecades {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header("Decades")
                LazyVGrid(columns: decadeColumns, alignment: .leading, spacing: Spacing.l) {
                    if isPlaceholder {
                        ForEach(Decade.startYears.prefix(decadeColumns.count), id: \.self) { year in
                            DecadeTile(
                                title: Self.placeholderDecade, detail: Self.placeholderSongs, startYear: year,
                                coverIDs: [], covers: session.covers
                            )
                        }
                    } else {
                        ForEach(home.decades) { decade in
                            decadeTile(decade)
                        }
                    }
                }
            }
        }
    }

    private func decadeTile(_ decade: Decade) -> some View {
        let songs = songCount(decade.trackIDs.count)
        return Button {
            PagePlayback.shuffle(decade.trackIDs, with: playback)
        } label: {
            DecadeTile(
                title: decade.title, detail: songs, startYear: decade.startYear,
                coverIDs: decade.coverIDs, covers: session.covers
            )
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityLabel(Text(verbatim: decade.spokenTitle))
        .accessibilityValue(Text(verbatim: songs))
        .accessibilityHint(Text("Shuffle"))
        .help(Text(verbatim: decade.spokenTitle))
        .symbolContextMenu {
            Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(decade.trackIDs, with: playback) }
            Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(decade.trackIDs, with: playback) }
            Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(decade.trackIDs) }
            Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(decade.trackIDs) }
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
        .symbolContextMenu {
            Button("Play", systemImage: TrackMenuIcon.play) { playback.play(trackIDs: ids, startAt: 0) }
            Button("Shuffle", systemImage: "shuffle") { playback.playShuffled(ids) }
            Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids) }
            Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids) }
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
                        .pointerStyle(.link)
                    }
                    ForEach(session.smartPlaylists.definitions) { playlist in
                        Button {
                            playlists.selection = .smartPlaylist(playlist.id)
                        } label: {
                            SmartPlaylistCard(
                                title: playlist.name, detail: songCount(session.smartPlaylists.count(playlist.id)),
                                systemImage: SmartPlaylists.systemImage
                            )
                        }
                        .buttonStyle(.plain)
                        .pointerStyle(.link)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        Text(verbatim: librarySentence.isEmpty ? Self.placeholderSentence : librarySentence)
            .font(.largeTitle.weight(.bold))
            .foregroundStyle(.secondary)
            .lineLimit(2, reservesSpace: true)
            .minimumScaleFactor(0.75)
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
    private func trackMenu(_ ids: [String]) -> some View {
        Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(ids, with: playback) }
        Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(ids, with: playback) }
        Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids) }
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids) }
    }

    @ViewBuilder
    private func albumMenu(_ album: AlbumRow) -> some View {
        let ids = playback.albumTrackIDs(album.id)
        Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(ids, with: playback) }
        Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(ids, with: playback) }
        Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids) }
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids) }
        Divider()
        Button("Show Artist", systemImage: TrackMenuIcon.artist) { pages.open(.artist(album.artistKey)) }
    }

    struct Columns: Equatable {
        let spotlight: Int
        let library: Int
        let decades: Int

        init(width: CGFloat) {
            let available = width - Spacing.xl * 2
            let spotlightWidth = width - Spacing.xl * 4
            spotlight = max(HomeView.minimumColumns, Int((spotlightWidth + Spacing.l) / (ArtistSpotlightShelf.cardMinimum + Spacing.l)))
            library = max(HomeView.minimumColumns, Int((available + Spacing.xl) / (CoverMetric.tileMinimum + Spacing.xl)))
            decades = max(HomeView.minimumColumns, Int((available + Spacing.l) / (HomeView.decadeMinimum + Spacing.l)))
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.xl, alignment: .top), count: liveWidth.homeColumns.library)
    }

    private var decadeColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.l, alignment: .top), count: liveWidth.homeColumns.decades)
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
        guard home.artistCount > 0 else { return "" }
        let artists = home.artistCount == 1 ? String(localized: "1 artist") : String(localized: "\(home.artistCount.formatted()) artists")
        let albums = content.albums.count == 1 ? String(localized: "1 album") : String(localized: "\(content.albums.count.formatted()) albums")
        let songs = content.tracks.count == 1 ? String(localized: "1 song") : String(localized: "\(content.tracks.count.formatted()) songs")
        let server = app.accountList.title(for: session.account)
        return String(localized: "\(artists), \(albums) and \(songs)\non \(server)")
    }

    private static let sectionSpacing: CGFloat = Spacing.xxl + Spacing.s
    private static let headerGap: CGFloat = Spacing.xl
    private static let placeholderSentence = "000 artists, 000 albums and 000 songs\non server"
    private static let minimumColumns = 2
    private static let minimumDecades = 2
    private static let mixHeight: CGFloat = 320
    private static let decadeMinimum: CGFloat = 240
    private static let mixRadius = Radius.artwork + Spacing.l
    private static let minimumSpotlight = 3
    private static let placeholderDecade = "’80s"
    private static let placeholderSongs = "240 songs"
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
