#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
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
    @State private var playlistCovers: [String: [String]] = [:]
    @State private var showsSettings = false
    @State private var isArranged = false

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
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Library")
        .toolbar {
            if app.isSynchronizing, !isPlaceholder {
                ToolbarItem(placement: .topBarLeading) {
                    ProgressView()
                        .accessibilityLabel(Text("Syncing library…"))
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "person.crop.circle") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) {
            NavigationStack {
                SettingsScreen(session: session)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsSettings = false }
                        }
                    }
            }
        }
        .refreshable { await app.refreshAndWait() }
        .task(id: content.revision) {
            let isLoaded = content.isLoaded
            recent = await Self.recentAlbums(content.albums)
            played = await Self.playedAlbums(tracks: content.tracks, albums: content.albums)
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
            statusCards
            shortcuts
            recentlyPlayed
            recentlyAdded
            playlistShelf
            libraryList
            smartPlaylistShelf
            summary
        }
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.xxl)
        .redacted(reason: isPlaceholder ? .placeholder : [])
        .disabled(isPlaceholder)
        .modifier(SkeletonPulse(isActive: isPlaceholder))
    }

    // MARK: Shortcuts

    private var shortcuts: some View {
        HStack(spacing: 0) {
            NavigationLink(value: MobileRoute.albums) {
                Shortcut(title: "Albums", systemImage: "square.stack", count: content.albums.count)
            }
            shortcutDivider
            NavigationLink(value: MobileRoute.tracks) {
                Shortcut(title: "Songs", systemImage: "music.note", count: content.tracks.count)
            }
            shortcutDivider
            NavigationLink(value: MobileRoute.genres) {
                Shortcut(title: "Genres", systemImage: "music.quarternote.3", count: content.browser.genres.count)
            }
            shortcutDivider
            NavigationLink {
                DownloadsScreen(session: session)
            } label: {
                Shortcut(title: "Downloaded", systemImage: "arrow.down.circle", count: session.downloads.downloadedIDs.count)
            }
        }
        .buttonStyle(RowStyle())
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Self.cardRadius, style: .continuous))
        .clipShape(.rect(cornerRadius: Self.cardRadius, style: .continuous))
        .padding(.horizontal, Self.margin)
    }

    private var shortcutDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1 / 3)
            .padding(.vertical, Spacing.l)
    }

    // MARK: Library

    private var libraryList: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            header("Library")
            VStack(spacing: 0) {
                NavigationLink(value: MobileRoute.albums) {
                    ListRow(title: "Albums", systemImage: "square.stack", count: content.albums.count)
                }
                NavigationLink(value: MobileRoute.artists) {
                    ListRow(title: "Artists", systemImage: "music.mic", count: nil)
                }
                NavigationLink(value: MobileRoute.tracks) {
                    ListRow(title: "Songs", systemImage: "music.note", count: content.tracks.count)
                }
                NavigationLink(value: MobileRoute.genres) {
                    ListRow(title: "Genres", systemImage: "guitars", count: content.browser.genres.count)
                }
                NavigationLink(value: MobileRoute.radio) {
                    ListRow(title: "Radio", systemImage: "dot.radiowaves.left.and.right", count: nil)
                }
                NavigationLink {
                    DownloadsScreen(session: session)
                } label: {
                    ListRow(title: "Downloaded", systemImage: "arrow.down.circle", count: session.downloads.downloadedIDs.count, isLast: true)
                }
            }
            .buttonStyle(RowStyle())
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Self.cardRadius, style: .continuous))
            .clipShape(.rect(cornerRadius: Self.cardRadius, style: .continuous))
            .padding(.horizontal, Self.margin)
        }
    }

    // MARK: Shelves

    @ViewBuilder
    private var recentlyPlayed: some View {
        if isPlaceholder || !played.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Recently Played")
                shelf {
                    if isPlaceholder {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            CoverCard(
                                eyebrow: Self.placeholderArtist, title: Self.placeholderAlbum, coverID: nil,
                                covers: session.covers
                            )
                            .containerRelativeFrame(.horizontal, count: isCompact ? 4 : 3, span: isCompact ? 3 : 1, spacing: Spacing.m)
                        }
                    }
                    ForEach(played) { album in
                        NavigationLink(value: MobileRoute.album(album.id)) {
                            CoverCard(
                                eyebrow: album.artist,
                                title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name,
                                coverID: album.coverArt,
                                covers: session.covers
                            )
                        }
                        .buttonStyle(PressStyle())
                        .containerRelativeFrame(.horizontal, count: isCompact ? 4 : 3, span: isCompact ? 3 : 1, spacing: Spacing.m)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var recentlyAdded: some View {
        if isPlaceholder || !recent.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Recently Added")
                shelf {
                    if isPlaceholder {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            TilePlaceholder(title: Self.placeholderAlbum, detail: Self.placeholderArtist, covers: session.covers)
                                .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 6, span: isCompact ? 4 : 1, spacing: Spacing.m)
                        }
                    }
                    ForEach(recent) { album in
                        NavigationLink(value: MobileRoute.album(album.id)) {
                            AlbumTile(album: album, covers: session.covers)
                        }
                        .buttonStyle(PressStyle())
                        .containerRelativeFrame(.horizontal, count: isCompact ? 9 : 6, span: isCompact ? 4 : 1, spacing: Spacing.m)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playlistShelf: some View {
        if isPlaceholder || !playlists.all.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header("Playlists") {
                    NavigationLink {
                        PlaylistListScreen(session: session)
                    } label: {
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
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Self.cardRadius, style: .continuous))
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

    private static let margin: CGFloat = Spacing.l
    private static let sectionSpacing: CGFloat = Spacing.xxl + Spacing.s
    private static let cardRadius: CGFloat = 18
    private static let placeholderCount = 4
    private static let placeholderArtist = "Artist Name"
    private static let placeholderAlbum = "Album Title"
    private static let placeholderPlaylist = "Playlist"
    private static let placeholderDetail = "24 songs"
}

private struct SkeletonPulse: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive, !reduceMotion {
            content.phaseAnimator([1, 0.6]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.9)
            }
        } else {
            content
        }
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

private struct CoverCard: View {
    let eyebrow: String
    let title: String
    let coverID: String?
    let covers: CoverArtCache

    @State private var panelHeight: CGFloat = 0

    var body: some View {
        Color(.secondarySystemGroupedBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .top) {
                CoverView(id: coverID, size: .large, covers: covers)
                    .mask(alignment: .top) {
                        GeometryReader { proxy in
                            Rectangle()
                                .frame(height: max(proxy.size.height - panelHeight, 0))
                        }
                    }
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .center, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(eyebrow)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(title)
                            .font(.headline)
                            .tracking(-0.2)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    ActionCircle(systemImage: "chevron.forward")
                }
                .padding(.horizontal, CardMetric.padding)
                .padding(.vertical, CardMetric.padding - Spacing.xs)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            }
            .clipShape(.rect(cornerRadius: CardMetric.radius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }
}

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
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: CardMetric.radius, style: .continuous))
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

private struct Shortcut: View {
    let title: LocalizedStringKey
    let systemImage: String
    let count: Int

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(.tint)
                .frame(height: Self.symbolHeight)
            Text(count, format: .number)
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.l)
        .padding(.horizontal, Spacing.xs)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private static let symbolHeight: CGFloat = 22
}

private struct ListRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let count: Int?
    var isLast = false

    var body: some View {
        HStack(spacing: Spacing.m + Spacing.xxs) {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(.tint)
                .frame(width: Self.symbolWidth)
            HStack(spacing: Spacing.s) {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer(minLength: Spacing.s)
                if let count {
                    Text(count, format: .number)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.trailing, Spacing.l)
            .frame(minHeight: Self.height)
            .overlay(alignment: .bottom) {
                if !isLast { Divider() }
            }
        }
        .padding(.leading, Spacing.l)
        .contentShape(.rect)
    }

    static let symbolWidth: CGFloat = 28
    static let height: CGFloat = 50
}

private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .clear)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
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
