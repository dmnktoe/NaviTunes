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

    @State private var page = Page()
    @State private var biography: String?
    @State private var showsBiography = false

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

    private var playback: Playback { session.playback }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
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
                .padding(.horizontal, Spacing.xxl)
                .padding(.vertical, Spacing.xl)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: artistKey) {
            biography = nil
            guard let id = ArtistKey.serverID(artistKey) else { return }
            let text = try? await session.client.artistInfo(id: id).plainBiography
            guard !Task.isCancelled else { return }
            biography = text
        }
        .overlay {
            if page.isReady, page.artist == nil {
                ContentUnavailableView("Artist Not Found", systemImage: "music.mic")
            }
        }
        .task(id: Inputs(revision: session.content.revision, artistKey: artistKey)) {
            guard session.content.isLoaded else { return }
            let loaded = await Self.load(artistKey: artistKey, albums: session.content.albums, tracks: session.content.tracks)
            guard !Task.isCancelled else { return }
            page = loaded
        }
    }

    // MARK: - Header

    private var name: String {
        let name = page.artist?.name ?? ""
        return name.isEmpty ? String(localized: "Unknown Artist") : name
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
                Text(name)
                    .font(.system(size: Self.nameSize, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)
                if page.isReady {
                    Text(counts)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if let biography {
                    biographyPreview(biography)
                }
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
        .animation(Motion.standard, value: biography)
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
        } else {
            CoverView(id: coverID, size: .large, covers: session.covers)
        }
    }

    private var backdrop: some View {
        backdropArtwork
            .scaledToFill()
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
                .lineLimit(Self.biographyLines)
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
#endif

