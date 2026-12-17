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
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var recent: [AlbumRow] = []
    @State private var played: [AlbumRow] = []
    @State private var spotlight: [SpotlightArtist] = []
    @State private var playlistCovers: [String: [String]] = [:]
    @State private var isArranged = false
    @State private var artistCount = 0
    @State private var syncPill: SyncPill.State?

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
        .navigationTitle("Library")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Shuffle All", systemImage: "shuffle") {
                    session.playback.playShuffled(content.tracks.map(\.id))
                }
                .disabled(content.tracks.isEmpty)
                libraryMenu
            }
        }
        .refreshable {
            app.refresh()
            try? await Task.sleep(for: Self.refreshHold)
        }
        .task {
            if !session.radio.hasLoadedStations { await session.radio.loadStations() }
        }
        .task(id: content.revision) {
            let isLoaded = content.isLoaded
            recent = await Self.recentAlbums(content.albums)
            played = await Self.playedAlbums(tracks: content.tracks, albums: content.albums)
            spotlight = await SpotlightArtist.pick(from: content.tracks)
            artistCount = content.browser.artists(genre: nil).count
            guard !Task.isCancelled, isLoaded else { return }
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
            if !content.isLoaded, let error = content.loadError {
                ContentUnavailableView(
                    "Library Unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("\(error) Pull down to try again.")
                )
            }
        }
    }

    private var sections: some View {
        LazyVStack(alignment: .leading, spacing: Self.sectionSpacing) {
            if !librarySentence.isEmpty || syncPill != nil {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if !librarySentence.isEmpty {
                        Text(verbatim: librarySentence)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let syncPill {
                        SyncPill(state: syncPill)
                            .unredacted()
                            .transition(.opacity.combined(with: .scale(scale: Self.pillEntryScale, anchor: .leading)))
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, -Spacing.l)
                .padding(.bottom, -Spacing.l)
            }
            statusCards
            recentlyPlayed
            libraryList
            recentlyAdded
            playlistShelf
            smartPlaylistShelf
            artistSpotlight
            summary
        }
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.xxl)
        .redacted(reason: isPlaceholder ? .placeholder : [])
        .disabled(isPlaceholder)
        .modifier(SkeletonShimmer(isActive: isPlaceholder))
        .animation(Motion.standard, value: isPlaceholder)
        .onChange(of: app.syncProgress) { _, progress in
            if syncPill != nil, let progress { syncPill = .syncing(progress) }
        }
        .task(id: app.isSynchronizing) {
            if app.isSynchronizing {
                try? await Task.sleep(for: Self.pillDelay)
                guard !Task.isCancelled, let progress = app.syncProgress else { return }
                withAnimation(Motion.standard) { syncPill = .syncing(progress) }
            } else if syncPill != nil {
                withAnimation(Motion.standard) { syncPill = .done }
                try? await Task.sleep(for: Self.pillLinger)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.standard) { syncPill = nil }
            }
        }
    }

    private var librarySentence: String {
        guard content.isLoaded, !content.tracks.isEmpty, artistCount > 0 else { return "" }
        let artists = artistCount == 1 ? String(localized: "1 artist") : String(localized: "\(artistCount.formatted()) artists")
        let albums = content.albums.count == 1 ? String(localized: "1 album") : String(localized: "\(content.albums.count.formatted()) albums")
        let songs = content.tracks.count == 1 ? String(localized: "1 song") : String(localized: "\(content.tracks.count.formatted()) songs")
        let server = app.accountList.title(for: session.account)
        return String(localized: "\(artists), \(albums) and \(songs)\non \(server)")
    }

    // MARK: Menu

    private var libraryMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") { app.refresh() }
                .disabled(app.isSynchronizing)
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

    private var libraryList: some View {
        VStack(spacing: 0) {
            NavigationLink(value: MobileRoute.artists) {
                ListRow(title: "Artists", systemImage: "music.mic", count: artistCount)
            }
            NavigationLink(value: MobileRoute.albums) {
                ListRow(title: "Albums", systemImage: "square.stack", count: content.albums.count)
            }
            NavigationLink(value: MobileRoute.tracks) {
                ListRow(title: "Songs", systemImage: "music.note", count: content.tracks.count)
            }
            NavigationLink(value: MobileRoute.genres) {
                ListRow(title: "Genres", systemImage: "guitars", count: content.browser.genres.count)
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
        if isPlaceholder || !played.isEmpty {
            VStack(alignment: .leading, spacing: Self.sectionSpacing) {
                continueListening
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
                                    .contextMenu { albumActions(album) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var continueListening: some View {
        if isPlaceholder {
            ContinueListeningCard(title: Self.placeholderAlbum, artist: Self.placeholderArtist, coverID: nil, covers: session.covers)
                .padding(.horizontal, Self.margin)
        } else if let album = played.first {
            NavigationLink(value: MobileRoute.album(album.id)) {
                ContinueListeningCard(
                    title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                    artist: album.artist,
                    coverID: album.coverArt,
                    covers: session.covers
                )
            }
            .buttonStyle(PressStyle())
            .overlay(alignment: .bottomTrailing) {
                Button {
                    session.playback.playInOrder(session.playback.albumTrackIDs(album.id))
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: Self.playSize, height: Self.playSize)
                        .glassEffect(.regular.tint(.accentColor), in: .circle)
                        .padding(Spacing.l)
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Text("Play \(album.name)"))
            }
            .contextMenu { albumActions(album) }
            .padding(.horizontal, Self.margin)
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
                            .contextMenu { albumActions(album) }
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
                    .containerRelativeFrame(.horizontal, count: isCompact ? 2 : 5, span: 1, spacing: Spacing.m)
                }
                ForEach(session.smartPlaylists.definitions) { playlist in
                    NavigationLink(value: MobileRoute.smartPlaylist(playlist.id)) {
                        smartCard(title: playlist.name, systemImage: SmartPlaylists.systemImage, count: session.smartPlaylists.count(playlist.id))
                    }
                    .buttonStyle(PressStyle())
                    .containerRelativeFrame(.horizontal, count: isCompact ? 2 : 5, span: 1, spacing: Spacing.m)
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
                .containerRelativeFrame(.horizontal, count: isCompact ? 2 : 5, span: 1, spacing: Spacing.m)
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
            Text(Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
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
                        .foregroundStyle(.orange)
                }
            }
        case .unauthorized:
            statusCard {
                Label("The server rejected the password. Enter it again in Settings.", systemImage: "lock.trianglebadge.exclamationmark")
                    .foregroundStyle(.red)
            }
        case .unknown, .online:
            EmptyView()
        }
        if let error = app.syncError {
            statusCard {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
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

    @concurrent
    private nonisolated static func recentAlbums(_ albums: [AlbumRow]) async -> [AlbumRow] {
        Array(
            albums.filter { $0.dateAdded != nil }
                .sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
                .prefix(20)
        )
    }

    @concurrent
    private nonisolated static func playedAlbums(tracks: [TrackRow], albums: [AlbumRow]) async -> [AlbumRow] {
        let albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recentTracks = tracks
            .filter { $0.lastPlayed != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        var seen = Set<String>()
        var result: [AlbumRow] = []
        for track in recentTracks {
            guard let id = track.albumID, seen.insert(id).inserted, let album = albumsByID[id] else { continue }
            result.append(album)
            if result.count == 12 { break }
        }
        return result
    }

    private static let margin = LibraryHomeMetric.margin
    private static let sectionSpacing: CGFloat = Spacing.xxl + Spacing.s
    private static let placeholderCount = 4
    private static let refreshHold: Duration = .milliseconds(700)
    private static let pillEntryScale: CGFloat = 0.92
    private static let pillDelay: Duration = .milliseconds(600)
    private static let pillLinger: Duration = .milliseconds(1400)
    private static let pinnedCount = 6
    private static let playSize: CGFloat = 48
    private static let minimumSpotlight = 3
    private static let recentCount = 8
    private static let placeholderArtist = "Artist Name"
    private static let placeholderAlbum = "Album Title"
    private static let placeholderPlaylist = "Playlist"
    private static let placeholderDetail = "24 songs"
}

private struct SkeletonShimmer: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive {
            content.mask {
                if reduceMotion {
                    Color.black.opacity(Self.restingOpacity)
                } else {
                    TimelineView(.animation) { context in
                        let cycle = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: Self.period) / Self.period
                        GeometryReader { proxy in
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(Self.restingOpacity), location: Self.bandStart),
                                    .init(color: .black, location: 0.5),
                                    .init(color: .black.opacity(Self.restingOpacity), location: 1 - Self.bandStart)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: proxy.size.width * Self.sweep, height: proxy.size.height)
                            .offset(x: proxy.size.width * (cycle * (Self.sweep - 1) - (Self.sweep - 1)))
                        }
                    }
                }
            }
        } else {
            content
        }
    }

    private static let restingOpacity = 0.45
    private static let bandStart = 0.38
    private static let sweep: CGFloat = 3
    private static let period: TimeInterval = 1.6
}

private struct SyncPill: View {
    enum State: Equatable {
        case syncing(SyncProgress)
        case done
    }

    let state: State

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Spacing.s) {
            switch state {
            case .syncing(let progress):
                Image(systemName: "arrow.triangle.2.circlepath")
                    .symbolEffect(.rotate, options: .repeat(.continuous), isActive: !reduceMotion)
                Text(progress.label)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .transition(.symbolEffect(.appear))
                Text("Up to Date")
            }
        }
        .animation(Motion.quick, value: state)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
    }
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
        VStack(spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: coverID, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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

private struct ContinueListeningCard: View {
    let title: String
    let artist: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
        HStack(spacing: Spacing.l) {
            CoverView(id: coverID, size: .grid, covers: covers)
                .frame(width: Self.coverSide)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Continue Listening")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .opacity(Self.secondaryOpacity)
                Text(verbatim: title)
                    .font(.title3.weight(.bold))
                    .tracking(-0.3)
                    .lineLimit(2)
                Text(verbatim: artist)
                    .font(.subheadline.weight(.medium))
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

    private static let coverSide: CGFloat = 112
    private static let playInset: CGFloat = 48
    private static let backdropBlur: CGFloat = 40
    private static let scrimOpacity = 0.3
    private static let secondaryOpacity = 0.8
}

private enum LibraryHomeMetric {
    static let margin: CGFloat = Spacing.l + Spacing.xs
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
