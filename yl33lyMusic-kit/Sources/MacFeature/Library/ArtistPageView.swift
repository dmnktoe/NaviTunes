#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistPageView: View {
    let artistKey: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var page: Page
    @State private var biography: Biography
    @State private var showsBiography = false
    @State private var showsSkeleton = false
    @State private var width: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(artistKey: String, session: AppModel.Session, pages: LibraryPageStack) {
        self.artistKey = artistKey
        self.session = session
        self.pages = pages
        let inputs = Inputs(revision: session.content.revision, artistKey: artistKey)
        _page = State(initialValue: Self.recent[inputs] ?? Page(artist: Self.knownArtist(key: artistKey, in: session.content)))
        _biography = State(initialValue: Self.biographies[artistKey] ?? (ArtistKey.serverID(artistKey) == nil ? .missing : .loading))
    }

    nonisolated struct Page: Sendable {
        var artist: ArtistIdentity?
        var albums = ArtistAlbums()
        var trackIDs: [String] = []
        var top: [TrackRow] = []
        var guests: [TrackRow] = []
        var mosaic: [String] = []
        var isCompilationArtist = false
        var isReady = false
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
    private static let biographyPlaceholder = String(repeating: "A biography of the artist, where they come from and how their music sounds. ", count: 6)

    private var playback: Playback { session.playback }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                ZStack(alignment: .topLeading) {
                    if page.isReady {
                        sections
                            .transition(.opacity)
                    } else if showsSkeleton {
                        skeletonSections
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, Spacing.xxl)
                .padding(.vertical, Spacing.xl)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .task(id: artistKey) {
            guard biography == .loading, let id = ArtistKey.serverID(artistKey) else { return }
            do {
                let text = try await session.client.artistInfo(id: id).plainBiography
                let loaded = text.map(Biography.text) ?? .missing
                Self.biographies[artistKey] = loaded
                biography = loaded
            } catch {
                guard !Task.isCancelled else { return }
                biography = .missing
            }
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

    private var sections: some View {
        VStack(alignment: .leading, spacing: Spacing.xxl) {
            if !page.top.isEmpty {
                trackGrid(Text("Most Played"), page.top)
            }
            if !page.albums.own.isEmpty {
                albumGrid(Text("Albums"), page.albums.own)
            }
            if !page.guests.isEmpty {
                trackGrid(Text("Appears On"), page.guests)
            }
            if !page.albums.appearances.isEmpty {
                albumGrid(
                    showsMosaic ? Text("Compilations") : Text("Compilations & Appearances"), page.albums.appearances
                )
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
                biographySlot
                PlayShuffleButtons(
                    emphasis: .neutral,
                    play: { PagePlayback.play(page.trackIDs, with: playback) },
                    shuffle: { PagePlayback.shuffle(page.trackIDs, with: playback) }
                )
                .frame(width: Self.buttonsWidth)
                .padding(.top, Spacing.s)
                .disabled(page.trackIDs.isEmpty)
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

    private var skeletonColumns: Int {
        let available = width - Spacing.xxl * 2
        return max(Self.skeletonMinimumColumns, Int((available + Spacing.xl) / (CoverMetric.tileMinimum + Spacing.xl)))
    }

    private var skeletonSections: some View {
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
                    ForEach(0..<skeletonColumns * Self.skeletonAlbumRows, id: \.self) { index in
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

    private func albumGrid(_ title: Text, _ albums: [AlbumRow]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(albums) { album in
                    AlbumTileButton(album: album, session: session, pages: pages)
                }
            }
        }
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
            mosaic: mosaic, isCompilationArtist: isCompilationArtist, isReady: true
        )
    }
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

