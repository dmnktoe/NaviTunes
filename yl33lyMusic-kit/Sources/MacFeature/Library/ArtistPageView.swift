#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistPageView: View {
    let artistKey: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var page: Page
    @State private var biography: Biography
    @State private var info: ArtistInfo?
    @State private var profile: ArtistProfile?
    @State private var similar: [SimilarArtist] = []
    @State private var showsBiography = false
    @State private var showsSkeleton = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(artistKey: String, session: AppModel.Session, pages: LibraryPageStack) {
        self.artistKey = artistKey
        self.session = session
        self.pages = pages
        let inputs = Inputs(revision: session.content.revision, artistKey: artistKey)
        _page = State(initialValue: Self.recent[inputs] ?? Page(artist: Self.knownArtist(key: artistKey, in: session.content)))
        _biography = State(initialValue: Self.biographies[artistKey] ?? (ArtistKey.serverID(artistKey) == nil ? .missing : .loading))
        _info = State(initialValue: Self.infos[artistKey])
    }

    nonisolated struct Page: Sendable {
        var artist: ArtistIdentity?
        var albums = ArtistAlbums()
        var trackIDs: [String] = []
        var top: [TrackRow] = []
        var guests: [TrackRow] = []
        var mosaic: [String] = []
        var facts = Facts()
        var isCompilationArtist = false
        var isReady = false
    }

    nonisolated struct Facts: Sendable {
        var firstYear: Int?
        var lastYear: Int?
        var genres: [String] = []
        var seconds = 0
        var plays = 0
        var favorites = 0

        var hasContent: Bool {
            firstYear != nil || !genres.isEmpty || seconds > 0 || plays > 0 || favorites > 0
        }

        var years: String? {
            guard let firstYear, let lastYear else { return nil }
            return firstYear == lastYear ? String(firstYear) : "\(firstYear)–\(lastYear)"
        }

        init() {}

        init(tracks: [TrackRow]) {
            var genreCounts: [String: Int] = [:]
            for track in tracks {
                if track.year > 0 {
                    firstYear = min(firstYear ?? track.year, track.year)
                    lastYear = max(lastYear ?? track.year, track.year)
                }
                for genre in track.genreList { genreCounts[genre, default: 0] += 1 }
                seconds += track.duration
                plays += track.playCount
                if track.isStarred { favorites += 1 }
            }
            genres = genreCounts
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(Facts.genreLimit)
                .map(\.key)
        }

        private static let genreLimit = 3
    }

    struct SimilarArtist: Identifiable {
        let id: String
        let name: String
    }

    private struct Inputs: Hashable {
        var revision: Int
        var artistKey: String
    }

    private enum Biography: Hashable {
        case loading
        case missing
        case text(String)
    }

    private static var recent: [Inputs: Page] = [:]
    private static let recentLimit = 8
    private static var biographies: [String: Biography] = [:]
    private static var infos: [String: ArtistInfo] = [:]

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.xl, alignment: .top)
    ]
    private static let topColumns = [
        GridItem(.flexible(), spacing: Spacing.xl, alignment: .top),
        GridItem(.flexible(), spacing: Spacing.xl, alignment: .top),
    ]
    private static let heroHeight: CGFloat = 380
    private static let nameSize: CGFloat = 52
    private static let buttonsWidth: CGFloat = 280
    private static let backdropBlur: CGFloat = 36
    private static let backdropOpacity = 0.85
    private static let backdropSaturation = 1.3
    private static let backdropFade = 0.35
    private static let ringOpacity = 0.18
    private static let heroShade = 0.03
    private static let biographyLines = 3
    private static let biographyWidth: CGFloat = 640
    private static let popoverWidth: CGFloat = 440
    private static let popoverHeight: CGFloat = 420
    private static let skeletonDelay = Duration.milliseconds(300)
    private static let skeletonTopSongs = 10
    private static let skeletonAlbumRows = 2
    private static let skeletonMinimumColumns = 2
    private static let reducedFade: Animation = .easeInOut(duration: 0.22)
    private static let namePlaceholder = "Artist Name"
    private static let countsPlaceholder = "00 albums, 000 songs"
    private static let similarSide: CGFloat = 120
    private static let biographyPlaceholder = String(repeating: "A biography of the artist, where they come from and how their music sounds. ", count: 6)

    private var playback: Playback { session.playback }

    var body: some View {
        GeometryReader { viewport in
            // Reserve the scrollbar gutter before asynchronous sections make the page scrollable.
            let gutter = NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
            let contentWidth = max(0, viewport.size.width - gutter)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    ZStack(alignment: .topLeading) {
                        if page.isReady {
                            sections
                                .transition(.opacity)
                        } else if showsSkeleton {
                            skeletonSections(width: contentWidth)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, Spacing.xxl)
                    .padding(.vertical, Spacing.xl)
                    .frame(width: contentWidth, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: artistKey) {
            guard let id = ArtistKey.serverID(artistKey) else { return }
            let loaded: ArtistInfo
            if let cached = Self.infos[artistKey] {
                loaded = cached
            } else {
                do {
                    loaded = try await session.client.artistInfo(id: id)
                } catch {
                    guard !Task.isCancelled else { return }
                    biography = .missing
                    return
                }
                Self.infos[artistKey] = loaded
            }
            if biography == .loading {
                let text = loaded.plainBiography.map(Biography.text) ?? .missing
                Self.biographies[artistKey] = text
                biography = text
            }
            info = loaded
            withAnimation(fade) { similar = Self.similarArtists(loaded, in: session.content) }
            guard let mbid = loaded.musicBrainzID, let found = await MusicBrainz.profile(artistID: mbid) else { return }
            guard !Task.isCancelled else { return }
            withAnimation(fade) { profile = found }
        }
        .task {
            try? await Task.sleep(for: Self.skeletonDelay)
            guard !Task.isCancelled else { return }
            withAnimation(fade) { showsSkeleton = true }
        }
        .overlay {
            if page.isReady, page.artist == nil {
                ContentUnavailableView("Artist Not Found", systemImage: "music.mic")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: page.isReady ? Formats.songCount(page.trackIDs.count) : String(localized: "Loading Library…"))
        }
        .task(id: inputs) {
            if let cached = Self.recent[inputs] {
                page = cached
                return
            }
            guard session.content.isLoaded else { return }
            let loaded = await Self.load(artistKey: artistKey, albums: session.content.albums, tracks: session.content.tracks)
            guard !Task.isCancelled else { return }
            Self.remember(loaded, for: inputs)
            if page.isReady {
                page = loaded
            } else {
                withAnimation(fade) { page = loaded }
            }
        }
    }

    private var inputs: Inputs {
        Inputs(revision: session.content.revision, artistKey: artistKey)
    }

    private var fade: Animation {
        reduceMotion ? Self.reducedFade : Motion.standard
    }

    private var showsTop: Bool {
        let guestIDs = Set(page.guests.map(\.id))
        return !page.top.isEmpty && !page.top.allSatisfy { guestIDs.contains($0.id) }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: Spacing.xxl) {
            if page.facts.hasContent {
                factChips
            }
            if showsTop {
                trackGrid(Text("Most Played"), page.top)
            }
            if !page.albums.own.isEmpty {
                albumGrid(Text("Albums"), page.albums.own, showsYear: true)
            }
            if !page.guests.isEmpty {
                trackGrid(Text("Appears On"), page.guests)
            }
            if !page.albums.appearances.isEmpty {
                albumGrid(
                    showsMosaic ? Text("Compilations") : Text("Compilations & Appearances"), page.albums.appearances
                )
            }
            if !similar.isEmpty {
                similarShelf
            }
        }
    }

    // MARK: - Header

    private var name: String? {
        guard let artist = page.artist else {
            return page.isReady ? String(localized: "Unknown Artist") : nil
        }
        return artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name
    }

    private var counts: String {
        let albumCount = page.albums.own.count + page.albums.appearances.count
        let songCount = page.trackIDs.count
        let albums = albumCount == 1 ? String(localized: "1 album") : String(localized: "\(albumCount.formatted()) albums")
        let songs = songCount == 1 ? String(localized: "1 song") : String(localized: "\(songCount.formatted()) songs")
        return albums + ", " + songs
    }

    private var coverID: String? {
        session.content.artistCovers.coverArt(artistKey: artistKey)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.xxl) {
            portrait
                .frame(width: CoverMetric.portrait, height: CoverMetric.portrait)
                .overlay {
                    Circle().strokeBorder(.white.opacity(Self.ringOpacity), lineWidth: Stroke.hairline * 2)
                }
                .elevation(.artwork)
            VStack(alignment: .leading, spacing: Spacing.s) {
                ZStack(alignment: .leading) {
                    if let name {
                        Text(name)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .textSelection(.enabled)
                            .transition(.opacity)
                    } else {
                        placeholder(Self.namePlaceholder)
                            .transition(.opacity)
                    }
                }
                .font(.system(size: Self.nameSize, weight: .bold))
                ZStack(alignment: .leading) {
                    if page.isReady {
                        Text(counts)
                            .transition(.opacity)
                    } else {
                        placeholder(Self.countsPlaceholder)
                            .transition(.opacity)
                    }
                }
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
                if let profileLine {
                    Text(verbatim: profileLine)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                biographySlot
                HStack(spacing: Spacing.xl) {
                    PlayShuffleButtons(
                        emphasis: .neutral,
                        play: { PagePlayback.play(page.trackIDs, with: playback) },
                        shuffle: { PagePlayback.shuffle(page.trackIDs, with: playback) }
                    )
                    .frame(width: Self.buttonsWidth)
                    .disabled(page.trackIDs.isEmpty)
                    if !links.isEmpty {
                        ArtistLinkRow(links: links)
                            .transition(.opacity)
                    }
                }
                .padding(.top, Spacing.s)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Spacing.xxl)
        .padding(.top, Spacing.xxl * 2)
        .padding(.bottom, Spacing.xl)
        .frame(maxWidth: .infinity, minHeight: Self.heroHeight, alignment: .bottomLeading)
        .background {
            ZStack {
                Color.black.opacity(Self.heroShade)
                backdrop
            }
        }
        .clipped()
        .animation(fade, value: biography)
        .animation(fade, value: profile)
        .animation(fade, value: info)
    }

    private var profileLine: String? {
        guard let profile else { return nil }
        let parts = [profile.kind?.title, profile.area, profile.activeYears].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var links: [ArtistLink] {
        var links = profile?.links ?? []
        if let url = info?.lastFmURL, !links.contains(where: { $0.service == .lastFm }) {
            links.append(ArtistLink(service: .lastFm, url: url))
        }
        if let id = info?.musicBrainzID, let url = MusicBrainz.artistURL(id) {
            links.append(ArtistLink(service: .musicBrainz, url: url))
        }
        return links
    }

    private func placeholder(_ text: String, lines: Int = 1) -> some View {
        Text(verbatim: text)
            .lineLimit(lines, reservesSpace: true)
            .redacted(reason: .placeholder)
            .skeletonShimmer(isActive: showsSkeleton)
            .opacity(showsSkeleton ? 1 : 0)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var biographySlot: some View {
        if biography != .missing {
            ZStack(alignment: .topLeading) {
                if case .text(let text) = biography {
                    biographyPreview(text)
                } else {
                    placeholder(Self.biographyPlaceholder, lines: Self.biographyLines)
                        .font(.callout)
                        .frame(maxWidth: Self.biographyWidth, alignment: .leading)
                        .transition(.opacity)
                }
            }
            .transition(.opacity)
        }
    }

    private var showsMosaic: Bool {
        page.isCompilationArtist || artistKey == Discography.variousArtistsID
    }

    @ViewBuilder
    private var portrait: some View {
        if showsMosaic {
            CompilationMosaic(coverIDs: page.mosaic, covers: session.covers)
                .clipShape(.circle)
        } else {
            ArtistImage(id: coverID, size: .large, covers: session.covers)
        }
    }

    @ViewBuilder
    private var backdropArtwork: some View {
        if showsMosaic {
            CompilationMosaic(coverIDs: page.mosaic, covers: session.covers)
                .aspectRatio(1, contentMode: .fit)
                .compositingGroup()
                .scaledToFill()
        } else {
            ArtistBackdrop(id: coverID, covers: session.covers, fade: fade)
        }
    }

    private var backdrop: some View {
        backdropArtwork
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .saturation(Self.backdropSaturation)
            .blur(radius: Self.backdropBlur, opaque: true)
            .opacity(Self.backdropOpacity)
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: Self.backdropFade), .init(color: .clear, location: 1)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func biographyPreview(_ text: String) -> some View {
        Button {
            showsBiography = true
        } label: {
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(Self.biographyLines, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: Self.biographyWidth, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Shows the whole biography"))
        .accessibilityHint("Shows the whole biography")
        .popover(isPresented: $showsBiography, arrowEdge: .bottom) {
            ScrollView {
                Text(text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Spacing.l)
            }
            .frame(width: Self.popoverWidth)
            .frame(maxHeight: Self.popoverHeight)
        }
        .transition(.opacity)
    }

    // MARK: - Skeleton

    private func skeletonColumns(width: CGFloat) -> Int {
        let available = width - Spacing.xxl * 2
        return max(Self.skeletonMinimumColumns, Int((available + Spacing.xl) / (CoverMetric.tileMinimum + Spacing.xl)))
    }

    private func skeletonSections(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxl) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Most Played")
                    .font(.title3.weight(.semibold))
                LazyVGrid(columns: Self.topColumns, alignment: .leading, spacing: Spacing.xs) {
                    ForEach(0..<Self.skeletonTopSongs, id: \.self) { index in
                        ArtistTrackSkeleton(index: index)
                    }
                }
                .skeletonShimmer()
            }
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Albums")
                    .font(.title3.weight(.semibold))
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                    ForEach(0..<skeletonColumns(width: width) * Self.skeletonAlbumRows, id: \.self) { index in
                        ArtistTileSkeleton(index: index)
                    }
                }
                .skeletonShimmer()
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading…"))
    }

    // MARK: - Songs

    private func trackGrid(_ title: Text, _ tracks: [TrackRow]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: Self.topColumns, alignment: .leading, spacing: Spacing.xs) {
                ForEach(tracks) { track in
                    TrackLabel(
                        track: track, covers: session.covers, isCurrent: playback.track?.id == track.id,
                        openArtist: { pages.open(.artist($0.key)) }
                    )
                    .albumNavigation { pages.open(.album($0)) }
                    .padding(.vertical, Spacing.xxs)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { play(tracks, from: track.id) }
                    .contextMenu {
                        PageTrackMenu(rows: [track], session: session, pages: pages) { play(tracks, from: track.id) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func play(_ tracks: [TrackRow], from id: String) {
        let ids = tracks.map { $0.id }
        guard let index = ids.firstIndex(of: id) else { return }
        playback.play(trackIDs: ids, startAt: index)
    }

    // MARK: - Albums

    private func albumGrid(_ title: Text, _ albums: [AlbumRow], showsYear: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(albums) { album in
                    AlbumTileButton(
                        album: album, session: session, pages: pages,
                        subtitle: showsYear && album.year > 0 ? String(album.year) : nil
                    )
                }
            }
        }
    }

    // MARK: - Facts

    private var factChips: some View {
        let facts = page.facts
        return ScrollView(.horizontal) {
            HStack(spacing: Spacing.s) {
                if let years = facts.years {
                    FactChip(systemImage: "calendar", text: years)
                }
                ForEach(facts.genres, id: \.self) { genre in
                    Button {
                        pages.open(.genre(genre))
                    } label: {
                        FactChip(systemImage: "guitars", text: genre)
                    }
                    .buttonStyle(.plain)
                    .pointerStyle(.link)
                    .help(Text("Show Genre"))
                }
                if facts.seconds > 0 {
                    FactChip(systemImage: "clock", text: Formats.totalDuration(seconds: facts.seconds))
                }
                if facts.plays > 0 {
                    FactChip(
                        systemImage: "play.circle",
                        text: Formats.count(facts.plays, one: String(localized: "play"), many: String(localized: "plays"))
                    )
                }
                if facts.favorites > 0 {
                    FactChip(
                        systemImage: "heart",
                        text: Formats.count(facts.favorites, one: String(localized: "favorite"), many: String(localized: "favorites"))
                    )
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Similar Artists

    private var similarShelf: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Similar Artists")
                .font(.title3.weight(.semibold))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.xl) {
                    ForEach(similar) { artist in
                        Button {
                            pages.open(.artist(artist.id))
                        } label: {
                            VStack(spacing: Spacing.s) {
                                ArtistImage(
                                    id: session.content.artistCovers.coverArt(artistKey: artist.id),
                                    size: .grid, covers: session.covers
                                )
                                .frame(width: Self.similarSide, height: Self.similarSide)
                                .elevation(.tile)
                                Text(verbatim: artist.name)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                    .frame(width: Self.similarSide)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .pointerStyle(.link)
                    }
                }
                .padding(.vertical, Spacing.xs)
            }
            .scrollIndicators(.hidden)
        }
    }

    private static func similarArtists(_ info: ArtistInfo, in content: LibraryContent) -> [SimilarArtist] {
        let known = Set(content.browser.artists(genre: nil).map(\.id))
        return info.similarArtists
            .filter { known.contains($0.id) }
            .map { SimilarArtist(id: $0.id, name: $0.name) }
    }

    private static func knownArtist(key: String, in content: LibraryContent) -> ArtistIdentity? {
        content.browser.artists(genre: nil).first { $0.id == key }.map {
            ArtistIdentity(key: $0.id, name: $0.name, sortName: $0.sortName)
        }
    }

    private static func remember(_ page: Page, for inputs: Inputs) {
        recent = recent.filter { $0.key.revision == inputs.revision }
        if recent.count >= recentLimit, recent[inputs] == nil {
            recent.removeAll()
        }
        recent[inputs] = page
    }

    @concurrent
    private nonisolated static func load(artistKey: String, albums: [AlbumRow], tracks: [TrackRow]) async -> Page {
        guard let artist = Discography.artist(key: artistKey, albums: albums, tracks: tracks) else {
            return Page(isReady: true)
        }
        let split = Discography.albums(of: artist, albums: albums, tracks: tracks)
        let all = Discography.tracks(of: artist, albums: split.all, tracks: tracks)
        let top = Discography.topTracks(of: artist, in: tracks, limit: 10)
        let guests = Discography.guestTracks(of: artist, albums: albums, tracks: tracks)
        let isCompilationArtist = Discography.isCompilationArtist(key: artist.key, name: artist.name, albums: albums)
        let mosaic = isCompilationArtist ? Discography.compilationCovers(of: artist.key, albums: albums) : []
        return Page(
            artist: artist, albums: split, trackIDs: all.map { $0.id }, top: top, guests: guests,
            mosaic: mosaic, facts: Facts(tracks: all), isCompilationArtist: isCompilationArtist, isReady: true
        )
    }
}

private struct FactChip: View {
    let systemImage: String
    let text: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs + Spacing.xxs)
            .background(.fill.tertiary, in: .capsule)
            .fixedSize()
    }
}

private struct ArtistLinkRow: View {
    let links: [ArtistLink]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((1...links.count).reversed(), id: \.self) { shown in
                row(shown: shown)
            }
            ArtistLinkMenu(links: links)
        }
        .font(.callout.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(shown: Int) -> some View {
        HStack(spacing: Spacing.s) {
            ForEach(Array(links.prefix(shown).enumerated()), id: \.element.id) { index, link in
                if index > 0 {
                    Text(verbatim: "·")
                        .foregroundStyle(.tertiary)
                }
                ArtistLinkButton(link: link)
            }
            if shown < links.count {
                ArtistLinkMenu(links: Array(links.dropFirst(shown)))
            }
        }
        .fixedSize()
    }
}

private struct ArtistLinkButton: View {
    let link: ArtistLink

    @State private var isHovered = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(link.url)
        } label: {
            Text(verbatim: link.service.title)
                .underline(isHovered)
                .foregroundStyle(isHovered ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .help(link.url.host() ?? link.url.absoluteString)
    }
}

private struct ArtistLinkMenu: View {
    let links: [ArtistLink]

    @State private var isHovered = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            ForEach(links) { link in
                Button {
                    openURL(link.url)
                } label: {
                    Label(link.service.title, systemImage: link.service.systemImage)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: Self.side, height: Self.side)
                .background(.fill.quaternary.opacity(isHovered ? 1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
        .help(String(localized: "More"))
        .accessibilityLabel(Text("More"))
    }

    private static let side: CGFloat = 24
}

private struct ArtistBackdrop: View {
    let id: String?
    let covers: CoverArtCache
    let fade: Animation

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.clear
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
                    .transition(.opacity)
            }
        }
        .task(id: id) {
            guard let id else {
                image = nil
                return
            }
            if let cached = covers.cachedImage(id: id, size: .large) {
                image = cached
                return
            }
            let loaded = try? await covers.image(id: id, size: .large)
            guard !Task.isCancelled else { return }
            withAnimation(fade) { image = loaded }
        }
    }
}

private struct ArtistTrackSkeleton: View {
    let index: Int

    var body: some View {
        HStack(spacing: Spacing.m) {
            RoundedRectangle(cornerRadius: Radius.thumbnail)
                .fill(.quaternary)
                .frame(width: CoverMetric.row, height: CoverMetric.row)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: Self.titles[index % Self.titles.count])
                Text(verbatim: Self.albums[index % Self.albums.count])
                    .font(.subheadline)
            }
            .lineLimit(1)
            .redacted(reason: .placeholder)
            Spacer(minLength: Spacing.s)
        }
        .padding(.vertical, Spacing.xxs)
    }

    private static let titles = ["Song Title", "A Much Longer Song Title", "Single", "Title Track", "Another Song"]
    private static let albums = ["Album Name", "Record", "A Longer Album Title", "EP", "Second Album"]
}

private struct ArtistTileSkeleton: View {
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .fill(.quaternary)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: Self.titles[index % Self.titles.count])
                    .font(AlbumNameLinks.titleFont)
                Text(verbatim: Self.subtitles[index % Self.subtitles.count])
                    .font(AlbumNameLinks.artistFont)
            }
            .lineLimit(1)
            .redacted(reason: .placeholder)
        }
    }

    private static let titles = ["Album Title", "A Longer Album Title", "Record", "Another Album", "EP", "Title Here"]
    private static let subtitles = ["Artist Name", "2000", "Artist", "1999"]
}
#endif

