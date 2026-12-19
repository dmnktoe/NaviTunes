#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct LibraryHomeScreen: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var recent: [AlbumRow] = []
    @State private var shuffles = 0
    @State private var played: [AlbumRow] = []
    @State private var spotlight: [SpotlightArtist] = []
    @State private var favorites = FavoritesArrangement()
    @State private var playlistCovers: [String: [String]] = [:]
    @State private var isArranged = false
    @State private var search = ""
    @State private var randomTrackIDs: [String] = []
    @State private var artistCount = 0
    @State private var syncPill: SyncStatus?
    @State private var isBadgeShown = false
    @State private var isPulling = false
    @State private var awaitsSyncResult = false
    @State private var continuePalette: ArtworkPalette?
    @State private var mix = DailyMix()
    @State private var decades: [Decade] = []
    @AppStorage(SettingsKey.mobileHomeSections) private var homeLayout = HomeLayout.standard

    private struct PlaylistInputs: Equatable {
        var revision: Int
        var playlists: [PlaylistsModel.Summary]
    }

    private var content: LibraryContent { session.content }
    private var playlists: PlaylistsModel { session.playlists }
    private var isCompact: Bool { sizeClass != .regular && verticalSizeClass != .compact }
    private var isAwaitingFirstSync: Bool { content.tracks.isEmpty && app.lastRefresh == nil }
    private var isPlaceholder: Bool {
        content.loadError == nil && (!(content.isLoaded && isArranged) || isAwaitingFirstSync)
    }
    private var isEmptyLibrary: Bool {
        content.isLoaded && content.tracks.isEmpty && !app.isSynchronizing && !isAwaitingFirstSync
    }

    var body: some View {
        Group {
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                home
            } else {
                LibrarySearchResults(session: session, text: search)
            }
        }
        .navigationTitle("yl33ly Music")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $search, placement: .toolbar, prompt: "Search Library")
        .searchToolbarBehavior(.minimize)
        .autocorrectionDisabled()
        .toolbar {
            if case .syncing(let progress)? = syncPill {
                ToolbarItem(placement: .topBarLeading) {
                    SyncPill(progress: progress)
                        .fixedSize()
                }
            } else if syncPill == .failed {
                ToolbarItem(placement: .topBarLeading) {
                    GlassEffectContainer {
                        if isBadgeShown {
                            Button { app.refresh() } label: {
                                SyncBadge(systemImage: "exclamationmark", tint: Palette.error)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Sync Failed"))
                            .accessibilityHint(Text("Try Again"))
                        }
                    }
                    .frame(width: SyncBadge.side, height: SyncBadge.side)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Edit Sections", systemImage: "slider.horizontal.3") {
                    navigator?.show(.homeSections)
                }
                libraryMenu
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: shuffles)
        .refreshable {
            await Task {
                isPulling = true
                awaitsSyncResult = true
                app.refresh()
                try? await Task.sleep(for: Self.refreshHold)
            }.value
            Task {
                try? await Task.sleep(for: Self.refreshSettle)
                isPulling = false
            }
        }
        .task(id: content.revision) {
            let isLoaded = content.isLoaded
            recent = await HomeShelves.recentlyAdded(content.albums)
            played = await HomeShelves.recentlyPlayed(tracks: content.tracks, albums: content.albums, since: content.historyStart)
            spotlight = await SpotlightArtist.pick(from: content.tracks)
            favorites = await FavoritesArrangement.arrange(content.tracks, order: .dateStarred)
            mix = await DailyMix.make(from: content.tracks)
            decades = await Decade.arrange(content.tracks)
            guard !Task.isCancelled, isLoaded else { return }
            artistCount = content.browser.artists(genre: nil).count
            updateRandomTracks()
            isArranged = true
        }
        .task(id: PlaylistInputs(revision: content.revision, playlists: playlists.all)) {
            var covers: [String: [String]] = [:]
            for playlist in playlists.all {
                covers[playlist.id] = coverIDs(for: playlists.tracks(of: playlist.id))
            }
            playlistCovers = covers
        }
        .overlay {
            if search.trimmingCharacters(in: .whitespaces).isEmpty, !content.isLoaded, let error = content.loadError {
                ContentUnavailableView(
                    "Library Unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("\(error) Pull down to try again.")
                )
            }
        }
    }

    private var home: some View {
        ScrollView {
            if isEmptyLibrary {
                ContentUnavailableView(
                    "No Music Yet", systemImage: "music.note.house",
                    description: Text("No songs were found on the server. Pull down to sync again.")
                )
                .containerRelativeFrame(.vertical)
            } else {
                sections
            }
        }
        .scrollDisabled(isPlaceholder)
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            statusCards
            ForEach(homeLayout.shown) { section in
                homeSection(section)
            }
            summary
        }
        .padding(.bottom, Spacing.xxl)
        .redacted(reason: isPlaceholder ? .placeholder : [])
        .disabled(isPlaceholder)
        .skeletonShimmer(isActive: isPlaceholder)
        .animation(Motion.standard, value: isPlaceholder)
        .onChange(of: app.syncProgress) { _, progress in
            if case .syncing? = syncPill, !isPulling, let progress { syncPill = .syncing(progress) }
        }
        .task(id: SyncPhase(isSynchronizing: app.isSynchronizing, isPulling: isPulling)) {
            guard !isPulling else { return }
            if app.isSynchronizing {
                try? await Task.sleep(for: Self.pillDelay)
                guard !Task.isCancelled, let progress = app.syncProgress else { return }
                isBadgeShown = false
                withAnimation(Motion.standard) { syncPill = .syncing(progress) }
            } else if app.syncError != nil {
                awaitsSyncResult = false
                syncPill = .failed
                await showBadge()
            } else if syncPill != nil || awaitsSyncResult {
                awaitsSyncResult = false
                isBadgeShown = false
                withAnimation(Motion.standard) { syncPill = nil }
            }
        }
    }

    private func showBadge() async {
        try? await Task.sleep(for: Self.badgeSettle)
        withAnimation(Self.badgeMorph) { isBadgeShown = true }
    }

    @ViewBuilder
    private func homeSection(_ section: HomeSection) -> some View {
        switch section {
        case .continueListening: continueListening
        case .randomSongs: randomSongs
        case .recentlyPlayed: recentlyPlayed
        case .favorites:
            FavoritesSpotlight(
                session: session, favorites: favorites, isPlaceholder: isPlaceholder, isCompact: isCompact, margin: Self.margin
            )
        case .recentlyAdded: recentlyAdded
        case .dailyMix: mixOfTheDay
        case .playlists: playlistShelf
        case .smartPlaylists: smartPlaylistShelf
        case .artists: artistSpotlight
        case .decades: decadeShelf
        }
    }

    // MARK: Menu

    private var libraryMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Section {
                Button("Sync Now", systemImage: "arrow.clockwise") { app.refresh() }
                    .disabled(app.isSynchronizing)
            }
            Button("Shuffle All", systemImage: "dice.fill") {
                shuffles += 1
                session.playback.playShuffled(content.tracks.map(\.id))
            }
            .disabled(content.tracks.isEmpty)
            Button("Settings", systemImage: "gearshape") { navigator?.show(.settings) }
            Button("New Playlist", systemImage: "music.note.list") { playlists.create() }
            Button("New Smart Playlist", systemImage: "gearshape.2") { session.smartPlaylists.createNew() }
            if app.accountList.accounts.count > 1 {
                Section("Server") {
                    ForEach(app.accountList.accounts, id: \.self) { account in
                        Button {
                            guard account != session.account else { return }
                            Task { await app.switchTo(account) }
                        } label: {
                            if account == session.account {
                                Label(app.accountList.title(for: account), systemImage: "checkmark")
                            } else {
                                Text(verbatim: app.accountList.title(for: account))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Library

    private static let randomTrackLimit = 18
    private static let randomColumnRows = 3

    private var randomColumnCount: Int {
        dynamicTypeSize.isAccessibilitySize ? 1 : (isCompact ? 6 : 5)
    }

    private var randomColumnSpan: Int {
        dynamicTypeSize.isAccessibilitySize ? 1 : (isCompact ? 5 : 2)
    }

    private func updateRandomTracks() {
        guard content.isLoaded else { return }
        randomTrackIDs = content.rows(for: randomTrackIDs).map(\.id)
        let remaining = min(Self.randomTrackLimit, content.tracks.count) - randomTrackIDs.count
        guard remaining > 0 else { return }
        let existing = Set(randomTrackIDs)
        randomTrackIDs += content.tracks.lazy.map(\.id).filter { !existing.contains($0) }.shuffled().prefix(remaining)
    }

    @ViewBuilder
    private var randomSongs: some View {
        let tracks = content.rows(for: randomTrackIDs)
        let ids = tracks.map(\.id)
        if !tracks.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.l) {
                    NavigationLink(value: MobileRoute.randomSongs(ids)) {
                        HStack(spacing: Spacing.xs) {
                            Text("Random Songs")
                                .font(.title2.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            Image(systemName: "chevron.forward")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: Spacing.xs)
                    Button("Play", systemImage: "play.fill") { session.playback.playInOrder(ids) }
                    Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(ids) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(.horizontal, Self.margin)
                shelf {
                    ForEach(Array(stride(from: 0, to: tracks.count, by: Self.randomColumnRows)), id: \.self) { offset in
                        VStack(spacing: Spacing.xs) {
                            ForEach(offset..<min(offset + Self.randomColumnRows, tracks.count), id: \.self) { index in
                                let track = tracks[index]
                                if index > offset { Divider().padding(.leading, CoverMetric.row + Spacing.m) }
                                Button {
                                    session.playback.play(trackIDs: ids, startAt: index)
                                } label: {
                                    TrackRowView(track: track, session: session)
                                        .frame(minHeight: 48)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .trackActions(track, session: session)
                            }
                        }
                        .containerRelativeFrame(.horizontal, count: randomColumnCount, span: randomColumnSpan, spacing: Spacing.m)
                    }
                }
            }
        }
    }

    // MARK: Shelves

    @ViewBuilder
    private var artistSpotlight: some View {
        if isPlaceholder || spotlight.count >= Self.minimumSpotlight {
            ArtistSpotlightShelf(
                session: session, artists: spotlight, isPlaceholder: isPlaceholder, isCompact: isCompact, margin: Self.margin
            )
            .padding(.bottom, -Self.sectionSpacing / 2)
        }
    }

    @ViewBuilder
    private var recentlyPlayed: some View {
        let earlier = Array(played.dropFirst().prefix(Self.pinnedCount - 1))
        if isPlaceholder || !earlier.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Recently Played")
                shelf {
                    if isPlaceholder {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            PinnedTile(title: Self.placeholderAlbum, coverID: nil, covers: session.covers)
                                .containerRelativeFrame(.horizontal, count: isCompact ? 7 : 6, span: isCompact ? 2 : 1, spacing: Spacing.m)
                        }
                    } else {
                        ForEach(earlier) { album in
                            NavigationLink(value: MobileRoute.album(album.id)) {
                                PinnedTile(
                                    title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                                    coverID: album.coverArt,
                                    covers: session.covers
                                )
                            }
                            .buttonStyle(PressStyle())
                            .containerRelativeFrame(.horizontal, count: isCompact ? 7 : 6, span: isCompact ? 2 : 1, spacing: Spacing.m)
                            .albumContextMenu(album, covers: session.covers) { albumActions(album) }
                        }
                    }
                }
            }
        }
    }

    private func cardPalette(for album: AlbumRow) -> ArtworkPalette? {
        album.coverArt == nil ? nil : continuePalette ?? .neutral
    }

    @ViewBuilder
    private var continueListening: some View {
        if isPlaceholder {
            ContinueListeningCard(title: Self.placeholderAlbum, artist: Self.placeholderArtist, coverID: nil, palette: nil, covers: session.covers)
                .padding(.horizontal, Self.margin)
        } else if let album = played.first {
            NavigationLink(value: MobileRoute.album(album.id)) {
                ContinueListeningCard(
                    title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                    artist: album.artist,
                    coverID: album.coverArt,
                    palette: cardPalette(for: album),
                    covers: session.covers
                )
            }
            .buttonStyle(PressStyle())
            .overlay(alignment: .trailing) {
                Button {
                    session.playback.playInOrder(session.playback.albumTrackIDs(album.id))
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: ContinueListeningCard.playGlyph, weight: .bold))
                        .foregroundStyle(cardPalette(for: album) == nil ? Color.white : Color.black)
                        .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                        .glassEffect(
                            .regular.tint(cardPalette(for: album) == nil ? Palette.accent : .white.opacity(ContinueListeningCard.playTint)).interactive(),
                            in: .circle
                        )
                        .padding(.trailing, ContinueListeningCard.playTrailing)
                        .padding(.vertical, ContinueListeningCard.inset)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Play \(album.name)"))
            }
            .albumContextMenu(album, covers: session.covers) { albumActions(album) }
            .padding(.horizontal, Self.margin)
            .animation(Motion.standard, value: continuePalette)
            .task(id: album.coverArt) {
                guard let id = album.coverArt,
                      let image = try? await session.covers.image(id: id, size: .grid) else { return }
                let palette = await ArtworkPalette.extract(from: image)
                guard !Task.isCancelled else { return }
                continuePalette = palette
            }
        }
    }

    @ViewBuilder
    private var mixOfTheDay: some View {
        if !isPlaceholder, !mix.trackIDs.isEmpty {
            let playback = session.playback
            let isCurrent = playback.isPlaying(from: mix.trackIDs)
            DailyMixPoster(
                eyebrow: String(localized: "Mix of the Day"),
                title: mix.title,
                detail: mixSummary,
                date: .now,
                coverIDs: mix.coverIDs,
                covers: session.covers,
                isPlaying: isCurrent && playback.isPlaying,
                play: {
                    if isCurrent { playback.togglePlayPause() } else { playback.playInOrder(mix.trackIDs) }
                },
                shuffle: { playback.playShuffled(mix.trackIDs) },
                open: { navigator?.show(.dailyMix) }
            )
            .frame(height: isCompact ? Self.mixHeight : Self.mixHeightRegular)
            .contextMenu {
                Button("Play", systemImage: "play") { playback.playInOrder(mix.trackIDs) }
                Button("Shuffle", systemImage: "shuffle") { playback.playShuffled(mix.trackIDs) }
            }
        }
    }

    private var mixSummary: String {
        [
            Formats.count(mix.trackIDs.count, one: String(localized: "song"), many: String(localized: "songs")),
            Formats.totalDuration(seconds: mix.duration)
        ].joined(separator: " · ")
    }

    @ViewBuilder
    private var decadeShelf: some View {
        if isPlaceholder || decades.count >= Self.minimumDecades {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Decades")
                shelf {
                    if isPlaceholder {
                        ForEach(Decade.startYears, id: \.self) { year in
                            DecadeTile(
                                title: Self.placeholderDecade, detail: Self.placeholderDetail, startYear: year,
                                coverIDs: [], covers: session.covers
                            )
                            .containerRelativeFrame(.horizontal, count: isCompact ? 5 : 4, span: isCompact ? 3 : 1, spacing: Spacing.m)
                        }
                    } else {
                        ForEach(decades) { decade in
                            decadeTile(decade)
                                .containerRelativeFrame(.horizontal, count: isCompact ? 5 : 4, span: isCompact ? 3 : 1, spacing: Spacing.m)
                        }
                    }
                }
            }
        }
    }

    private func decadeTile(_ decade: Decade) -> some View {
        let songs = Formats.count(decade.trackIDs.count, one: String(localized: "song"), many: String(localized: "songs"))
        return Button {
            session.playback.playShuffled(decade.trackIDs)
        } label: {
            DecadeTile(
                title: decade.title, detail: songs, startYear: decade.startYear,
                coverIDs: decade.coverIDs, covers: session.covers
            )
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: decade.spokenTitle))
        .accessibilityValue(Text(verbatim: songs))
        .accessibilityHint(Text("Shuffle"))
        .contextMenu {
            Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(decade.trackIDs) }
            Button("Play", systemImage: "play") { session.playback.playInOrder(decade.trackIDs) }
        }
    }

    @ViewBuilder
    private var recentlyAdded: some View {
        if isPlaceholder || !recent.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Recently Added")
                LazyVGrid(columns: columns(isCompact ? 2 : 4), alignment: .leading, spacing: Spacing.xl) {
                    if isPlaceholder {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            TilePlaceholder(title: Self.placeholderAlbum, detail: Self.placeholderArtist, covers: session.covers)
                        }
                    } else {
                        ForEach(recent.prefix(isCompact ? Self.recentCount : Self.recentCount * 2)) { album in
                            NavigationLink(value: MobileRoute.album(album.id)) {
                                AlbumTile(album: album, covers: session.covers)
                            }
                            .buttonStyle(PressStyle())
                            .albumContextMenu(album, covers: session.covers) { albumActions(album) }
                        }
                    }
                }
                .padding(.horizontal, Self.margin)
            }
        }
    }

    @ViewBuilder
    private func albumActions(_ album: AlbumRow) -> some View {
        let playback = session.playback
        Button("Play", systemImage: "play") { playback.playInOrder(playback.albumTrackIDs(album.id)) }
        Button("Shuffle", systemImage: "shuffle") { playback.playShuffled(playback.albumTrackIDs(album.id)) }
    }

    private func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.m, alignment: .top), count: count)
    }

    @ViewBuilder
    private var playlistShelf: some View {
        if isPlaceholder || !playlists.all.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Playlists") {
                    NavigationLink(value: MobileRoute.playlists) {
                        HStack(spacing: Spacing.xxs) {
                            Text("Show All")
                            Image(systemName: "chevron.forward")
                                .imageScale(.small)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.tint)
                    }
                }
                shelf {
                    if isPlaceholder, playlists.all.isEmpty {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            PlaylistCard(
                                name: Self.placeholderPlaylist, detail: Self.placeholderDetail, coverIDs: [],
                                covers: session.covers
                            )
                            .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 6, span: isCompact ? 4 : 1, spacing: Spacing.m)
                        }
                    }
                    ForEach(playlists.all) { playlist in
                        NavigationLink(value: MobileRoute.playlist(playlist.id)) {
                            PlaylistCard(
                                name: playlist.name,
                                detail: Formats.count(playlists.tracks(of: playlist.id).count, one: String(localized: "song"), many: String(localized: "songs")),
                                coverIDs: playlistCovers[playlist.id] ?? [],
                                covers: session.covers
                            )
                        }
                        .buttonStyle(PressStyle())
                        .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 6, span: isCompact ? 4 : 1, spacing: Spacing.m)
                        .contextMenu {
                            let ids = playlists.tracks(of: playlist.id)
                            Button("Play", systemImage: "play") { session.playback.playInOrder(ids) }
                            Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(ids) }
                        }
                    }
                }
            }
        }
    }

    private var smartPlaylistShelf: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            header("Smart Playlists")
            shelf {
                ForEach(SmartList.allCases) { list in
                    NavigationLink(value: MobileRoute.smartList(list)) {
                        smartCard(title: list.title, systemImage: list.systemImage, count: smartLists.count(list))
                    }
                    .buttonStyle(PressStyle())
                    .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 5, span: isCompact ? 4 : 1, spacing: Spacing.m)
                }
                ForEach(session.smartPlaylists.definitions) { playlist in
                    NavigationLink(value: MobileRoute.smartPlaylist(playlist.id)) {
                        smartCard(title: playlist.name, systemImage: SmartPlaylists.systemImage, count: session.smartPlaylists.count(playlist.id))
                    }
                    .buttonStyle(PressStyle())
                    .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 5, span: isCompact ? 4 : 1, spacing: Spacing.m)
                    .contextMenu {
                        Button("Edit", systemImage: "slider.horizontal.3") { session.smartPlaylists.edit(playlist.id) }
                        Button("Duplicate", systemImage: "plus.square.on.square") { _ = session.smartPlaylists.duplicate(playlist.id) }
                        Button("Delete", systemImage: "trash", role: .destructive) { session.smartPlaylists.confirmingDeletion = playlist }
                    }
                }
                Button { session.smartPlaylists.createNew() } label: {
                    SmartCard(eyebrow: nil, title: String(localized: "New Smart Playlist"), systemImage: "plus", action: "plus")
                }
                .buttonStyle(PressStyle())
                .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 5, span: isCompact ? 4 : 1, spacing: Spacing.m)
            }
        }
    }

    private func smartCard(title: String, systemImage: String, count: Int) -> some View {
        SmartCard(
            eyebrow: Formats.count(count, one: String(localized: "song"), many: String(localized: "songs")),
            title: title,
            systemImage: systemImage
        )
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        header(title) { EmptyView() }
    }

    private func header(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.weight(.semibold))
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.m)
            trailing()
        }
        .padding(.horizontal, Self.margin)
    }

    private func shelf(@ViewBuilder content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Spacing.m) {
                content()
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, Self.margin, for: .scrollContent)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private var summary: some View {
        if content.isLoaded, !content.tracks.isEmpty {
            VStack(spacing: Spacing.xs) {
                if !librarySentence.isEmpty {
                    Text(verbatim: librarySentence)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize))
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Self.margin)
        }
    }

    private var librarySentence: String {
        guard artistCount > 0 else { return "" }
        let artists = artistCount == 1 ? String(localized: "1 artist") : String(localized: "\(artistCount.formatted()) artists")
        let albums = content.albums.count == 1 ? String(localized: "1 album") : String(localized: "\(content.albums.count.formatted()) albums")
        let songs = content.tracks.count == 1 ? String(localized: "1 song") : String(localized: "\(content.tracks.count.formatted()) songs")
        let server = app.accountList.title(for: session.account)
        return String(localized: "\(artists), \(albums) and \(songs)\non \(server)")
    }

    // MARK: Status

    @ViewBuilder
    private var statusCards: some View {
        switch app.connection {
        case .offline(let reason):
            statusCard {
                Label {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("Server Unreachable")
                        Text("You’re seeing the library as it was last loaded. \(reason)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "wifi.slash")
                        .foregroundStyle(Palette.warning)
                }
            }
        case .unauthorized:
            statusCard {
                Label("The server rejected the password. Enter it again in Settings.", systemImage: "lock.trianglebadge.exclamationmark")
                    .foregroundStyle(Palette.error)
            }
        case .unknown, .online:
            EmptyView()
        }
    }

    private func statusCard(@ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: CardMetric.radius, style: .continuous))
            .padding(.horizontal, Self.margin)
    }

    // MARK: Data

    private func coverIDs(for trackIDs: [String]) -> [String] {
        PlaylistArtwork.coverIDs(of: content.rows(for: trackIDs))
    }

    private static let margin = LibraryHomeMetric.margin
    private static let sectionSpacing: CGFloat = Spacing.xxl + Spacing.s
    private static let placeholderCount = 4
    private static let refreshHold: Duration = .milliseconds(700)
    private static let refreshSettle: Duration = .milliseconds(500)
    private static let pillDelay: Duration = .milliseconds(600)
    private static let badgeSettle: Duration = .milliseconds(50)
    private static let badgeMorph: Animation = .bouncy(duration: 0.5)
    private static let pinnedCount = 6
    private static let minimumSpotlight = 3
    private static let minimumDecades = 2
    private static let mixHeight: CGFloat = 420
    private static let mixHeightRegular: CGFloat = 380
    private static let recentCount = 8
    private static let placeholderArtist = "Artist Name"
    private static let placeholderAlbum = "Album Title"
    private static let placeholderPlaylist = "Playlist"
    private static let placeholderDetail = "24 songs"
    private static let placeholderDecade = "’80s"
}

private struct SyncPhase: Equatable {
    let isSynchronizing: Bool
    let isPulling: Bool
}

private enum SyncStatus: Equatable {
    case syncing(SyncProgress)
    case failed
}

private struct SyncPill: View {
    let progress: SyncProgress

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .symbolEffect(.rotate, options: .repeat(.continuous), isActive: !reduceMotion)
            Text(progress.label)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct SyncBadge: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.footnote.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: Self.dot, height: Self.dot)
            .background(tint, in: .circle)
            .frame(width: Self.side, height: Self.side)
            .glassEffect(.regular, in: .circle)
            .glassEffectTransition(.materialize)
    }

    static let side: CGFloat = 44
    private static let dot: CGFloat = 28
}

private struct TilePlaceholder: View {
    let title: String
    let detail: String
    let covers: CoverArtCache

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: nil, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.medium))
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Cards

private struct SmartCard: View {
    let eyebrow: String?
    let title: String
    let systemImage: String
    var action = "chevron.forward"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow ?? " ")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityHidden(eyebrow == nil)
            Text(title)
                .font(.headline)
                .tracking(-0.2)
                .lineLimit(2, reservesSpace: true)
                .padding(.top, Spacing.xxs)
            Spacer(minLength: Spacing.l)
            HStack(alignment: .center) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                ActionCircle(systemImage: action)
            }
        }
        .padding(CardMetric.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: CardMetric.smartHeight)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: CardMetric.radius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private struct ActionCircle: View {
    let systemImage: String

    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        Image(systemName: systemImage)
            .font(.footnote.weight(.bold))
            .foregroundStyle(.secondary)
            .opacity(redactionReasons.isEmpty ? 1 : 0)
            .frame(width: CardMetric.action, height: CardMetric.action)
            .background(Color(.tertiarySystemFill), in: .circle)
            .accessibilityHidden(true)
    }
}

private enum CardMetric {
    static let padding: CGFloat = Spacing.l + Spacing.xxs
    static let radius: CGFloat = 18
    static let action: CGFloat = 28
    static let smartHeight: CGFloat = 150
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

private struct PinnedTile: View {
    let title: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: coverID, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct LibraryBrowseScreen: View {
    let session: AppModel.Session

    private var content: LibraryContent { session.content }

    var body: some View {
        ScrollView {
            libraryList
        }
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: MobileRoute.settings) {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .task {
            if !session.radio.hasLoadedStations { await session.radio.loadStations() }
        }
    }

    private var libraryList: some View {
        VStack(spacing: 0) {
            NavigationLink(value: MobileRoute.artists) {
                ListRow(title: "Artists", systemImage: "music.mic", count: content.browser.artists(genre: nil).count)
            }
            NavigationLink(value: MobileRoute.albums) {
                ListRow(title: "Albums", systemImage: "square.stack", count: content.albums.count)
            }
            NavigationLink(value: MobileRoute.compilations) {
                ListRow(
                    title: "Compilations", systemImage: "person.2.crop.square.stack",
                    count: content.albums.count(where: \.isCompilation)
                )
            }
            NavigationLink(value: MobileRoute.tracks) {
                ListRow(title: "Songs", systemImage: "music.note", count: content.tracks.count)
            }
            NavigationLink(value: MobileRoute.genres) {
                ListRow(title: "Genres", systemImage: "guitars", count: content.browser.genres.count)
            }
            NavigationLink(value: MobileRoute.playlists) {
                ListRow(title: "Playlists", systemImage: "music.note.list", count: session.playlists.all.count)
            }
            NavigationLink(value: MobileRoute.smartList(.favorites)) {
                ListRow(title: "Favorites", systemImage: "heart.fill")
            }
            NavigationLink(value: MobileRoute.radio) {
                ListRow(title: "Radio", systemImage: "dot.radiowaves.left.and.right", count: session.radio.stations.count)
            }
            NavigationLink {
                DownloadsScreen(session: session)
            } label: {
                ListRow(title: "Downloaded", systemImage: "arrow.down.circle", count: session.downloads.downloadedIDs.count, isLast: true)
            }
        }
        .buttonStyle(RowStyle())
        .padding(.bottom, Spacing.xl)
    }

}

private struct ListRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var count = 0
    var isLast = false

    var body: some View {
        HStack(spacing: Spacing.l) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: Self.symbolWidth)
            HStack(spacing: Spacing.s) {
                Text(title)
                    .font(.title3)
                    .foregroundStyle(.primary)
                Spacer(minLength: Spacing.s)
                if count > 0 {
                    Text(count, format: .number)
                        .font(.body)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.trailing, LibraryHomeMetric.margin)
            .frame(minHeight: Self.height)
            .overlay(alignment: .bottom) {
                if !isLast { Divider() }
            }
        }
        .padding(.leading, LibraryHomeMetric.margin)
        .contentShape(.rect)
    }

    private static let symbolWidth: CGFloat = 28
    private static let height: CGFloat = 50
}

private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .clear)
    }
}

struct ContinueListeningCard: View {
    let title: String
    let artist: String
    let coverID: String?
    let palette: ArtworkPalette?
    let covers: CoverArtCache

    var body: some View {
        HStack(spacing: Spacing.l) {
            CoverView(id: coverID, size: .grid, covers: covers)
                .frame(width: Self.coverSide)
                .clipShape(.rect(cornerRadius: Self.coverRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Self.coverRadius, style: .continuous)
                        .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
                }
                .shadow(color: .black.opacity(Self.coverShadowOpacity), radius: Self.coverShadowRadius, y: Self.coverShadowOffset)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Continue Listening")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(isTinted ? AnyShapeStyle(.white.opacity(Self.eyebrowOpacity)) : AnyShapeStyle(.secondary))
                    .padding(.bottom, Spacing.xxs)
                Text(verbatim: title)
                    .font(.title3.weight(.bold))
                    .tracking(-0.3)
                    .lineLimit(2)
                Text(verbatim: artist)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isTinted ? AnyShapeStyle(.white.opacity(Self.artistOpacity)) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
            .padding(.trailing, Self.playInset)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isTinted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(Self.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let palette {
                MeshGradient(width: 3, height: 3, points: Self.meshPoints, colors: palette.colors)
                    .overlay {
                        LinearGradient(
                            colors: [.white.opacity(Self.sheenOpacity), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    }
            } else {
                Color(.secondarySystemBackground)
            }
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(isTinted ? AnyShapeStyle(.white.opacity(Self.edgeOpacity)) : AnyShapeStyle(.primary.opacity(Self.edgeOpacity)), lineWidth: Stroke.hairline)
        }
        .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .environment(\.colorScheme, isTinted ? .dark : colorScheme)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @Environment(\.colorScheme) private var colorScheme

    private var isTinted: Bool { palette != nil }

    static let inset: CGFloat = Spacing.m
    static let playTrailing: CGFloat = Spacing.l + Spacing.xs
    static let playGlyph: CGFloat = 18
    static let playTint = 0.85
    private static let coverSide: CGFloat = 112
    private static let coverRadius: CGFloat = Radius.artwork
    private static let cornerRadius: CGFloat = coverRadius + inset
    private static let playInset: CGFloat = CoverPlayButton.large + playTrailing
    private static let meshPoints: [SIMD2<Float>] = [
        [0, 0], [0.5, 0], [1, 0],
        [0, 0.5], [0.6, 0.45], [1, 0.5],
        [0, 1], [0.5, 1], [1, 1],
    ]
    private static let sheenOpacity = 0.1
    private static let eyebrowOpacity = 0.65
    private static let artistOpacity = 0.75
    private static let edgeOpacity = 0.12
    private static let coverShadowOpacity = 0.35
    private static let coverShadowRadius: CGFloat = 12
    private static let coverShadowOffset: CGFloat = 6
}

private enum LibraryHomeMetric {
    static let margin: CGFloat = Spacing.l
}

private struct PlaylistCard: View {
    let name: String
    let detail: String
    let coverIDs: [String]
    let covers: CoverArtCache

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            PlaylistArtwork(coverIDs: coverIDs, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

#endif
