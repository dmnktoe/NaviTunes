#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct FavoritesScreen: View {
    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case dateStarred, title, artist, album, playCount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .dateStarred: String(localized: "Recently Favorited")
            case .title: String(localized: "Title")
            case .artist: String(localized: "Artist")
            case .album: String(localized: "Album")
            case .playCount: String(localized: "Most Played")
            }
        }
    }

    nonisolated struct Artist: Sendable, Identifiable {
        var id: String
        var name: String
        var count: Int
    }

    nonisolated struct Arrangement: Sendable {
        var rows: [TrackRow] = []
        var coverIDs: [String] = []
        var artists: [Artist] = []
        var duration = 0
    }

    let session: AppModel.Session

    @Environment(Navigator.self) private var navigator: Navigator?
    @AppStorage("mobileFavoritesOrder") private var storedOrder = Order.dateStarred.rawValue
    @State private var arrangement = Arrangement()
    @State private var isReady = false
    @State private var heroHeight: CGFloat = 0
    @State private var isPastHero = false

    private struct Inputs: Equatable {
        var revision: Int
        var order: String
    }

    private var playback: Playback { session.playback }
    private var rows: [TrackRow] { arrangement.rows }

    var body: some View {
        List {
            if !rows.isEmpty {
                Section {
                    hero
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    if arrangement.artists.count >= Self.minimumArtists {
                        artistShelf
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                }
                .listSectionSeparator(.hidden)
                Section {
                    TrackRows(rows: rows, session: session)
                        .listRowBackground(Color.clear)
                } footer: {
                    ListFooter(tracks: rows)
                }
                .listSectionSeparator(.hidden, edges: .bottom)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: rows.isEmpty ? [] : .top)
        .scrollEdgeEffectHidden(!rows.isEmpty && !isPastHero, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > heroHeight * Self.heroTitleThreshold
        } action: { _, isPast in
            isPastHero = isPast
        }
        .navigationTitle(rows.isEmpty || isPastHero ? String(localized: "Favorites") : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(rows.isEmpty || isPastHero ? nil : .dark, for: .navigationBar)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Sort", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort By", selection: $storedOrder) {
                            ForEach(Order.allCases) { order in
                                Text(order.title).tag(order.rawValue)
                            }
                        }
                    }
                    .tint(isPastHero ? nil : Color.white)
                }
            }
        }
        .task(id: Inputs(revision: session.content.revision, order: storedOrder)) {
            let order = Order(rawValue: storedOrder) ?? .dateStarred
            let arranged = await Self.arranged(session.content.tracks, order: order)
            guard !Task.isCancelled else { return }
            arrangement = arranged
            isReady = true
        }
        .overlay {
            if !isReady {
                ProgressView()
            } else if rows.isEmpty {
                ContentUnavailableView(
                    SmartList.favorites.title, systemImage: "heart",
                    description: Text(SmartList.favorites.emptyDescription)
                )
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        FavoritesHeader(coverIDs: arrangement.coverIDs, covers: session.covers) {
            VStack(spacing: Spacing.l) {
                Image(systemName: "heart.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.badgeSize, height: Self.badgeSize)
                    .glassEffect(.regular.tint(.pink), in: .circle)
                    .accessibilityHidden(true)
                VStack(spacing: Spacing.xs) {
                    Text("Favorites")
                        .font(.largeTitle.weight(.bold))
                        .tracking(-0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: [
                        Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")),
                        Formats.totalDuration(seconds: arrangement.duration)
                    ].joined(separator: " · "))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(Self.secondaryOpacity))
                }
                .accessibilityElement(children: .combine)
                PlayShuffleButtons(
                    emphasis: .neutral,
                    play: { playback.playInOrder(rows.map(\.id)) },
                    shuffle: { playback.playShuffled(rows.map(\.id)) }
                )
                .frame(maxWidth: Self.buttonsMaxWidth)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Self.margin)
            .padding(.bottom, Spacing.xl)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heroHeight = $0 }
        .padding(.bottom, Spacing.l)
    }

    // MARK: Artists

    private var artistShelf: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Top Artists")
                .font(.title3.weight(.semibold))
                .tracking(-0.3)
                .padding(.horizontal, Self.margin)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Spacing.m) {
                    ForEach(arrangement.artists) { artist in
                        Button {
                            navigator?.show(.artist(key: artist.id, name: artist.name))
                        } label: {
                            ArtistChip(
                                name: artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name,
                                detail: Formats.count(artist.count, one: String(localized: "song"), many: String(localized: "songs")),
                                coverID: session.content.artistCovers.coverArt(artistKey: artist.id),
                                covers: session.covers
                            )
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Self.margin, for: .scrollContent)
            .scrollClipDisabled()
        }
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.l)
    }

    // MARK: Data

    @concurrent
    private nonisolated static func arranged(_ tracks: [TrackRow], order: Order) async -> Arrangement {
        let starred = tracks.filter(\.isStarred)
        let rows: [TrackRow]
        switch order {
        case .dateStarred:
            let tieBreak = TrackSort(.albumArtist)
            rows = starred.sorted { first, second in
                let firstDate = first.dateStarred ?? .distantFuture
                let secondDate = second.dateStarred ?? .distantFuture
                if firstDate != secondDate { return firstDate > secondDate }
                return tieBreak.compare(first, second) == .orderedAscending
            }
        case .title:
            rows = starred.sorted(using: TrackSort(.title))
        case .artist:
            rows = starred.sorted(using: TrackSort(.artist))
        case .album:
            rows = starred.sorted(using: TrackSort(.album))
        case .playCount:
            rows = starred.sorted(using: TrackSort(.playCount, order: .reverse))
        }

        var seenCovers = Set<String>()
        var coverIDs: [String] = []
        for row in rows {
            guard let cover = row.coverArt, seenCovers.insert(cover).inserted else { continue }
            coverIDs.append(cover)
            if coverIDs.count == coverLimit { break }
        }

        var byArtist: [String: Artist] = [:]
        for row in starred where !row.isCompilation {
            let key = row.albumArtistKey
            byArtist[key, default: Artist(id: key, name: row.albumArtist, count: 0)].count += 1
        }
        let artists = byArtist.values
            .sorted { first, second in
                if first.count != second.count { return first.count > second.count }
                return (first.name, first.id) < (second.name, second.id)
            }
            .prefix(artistLimit)

        return Arrangement(
            rows: rows, coverIDs: coverIDs, artists: Array(artists),
            duration: rows.reduce(0) { $0 + $1.duration }
        )
    }

    private static let margin: CGFloat = Spacing.l + Spacing.xs
    private static let buttonsMaxWidth: CGFloat = 520
    private static let badgeSize: CGFloat = 56
    private static let secondaryOpacity = 0.75
    private static let heroTitleThreshold: CGFloat = 0.7
    private static let minimumArtists = 3
    private nonisolated static let coverLimit = 12
    private nonisolated static let artistLimit = 12
}

private struct ArtistChip: View {
    let name: String
    let detail: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
        VStack(spacing: Spacing.s) {
            ArtistImage(id: coverID, size: .grid, covers: covers)
                .frame(width: Self.imageSize, height: Self.imageSize)
                .elevation(.tile)
            VStack(spacing: 1) {
                Text(name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .frame(width: Self.imageSize + Spacing.m)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private static let imageSize: CGFloat = 84
}

private struct FavoritesHeader<Content: View>: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .background {
                    ZStack {
                        LinearGradient(colors: [FavoritesHeaderStyle.night, FavoritesHeaderStyle.plum], startPoint: .top, endPoint: .bottom)
                        VStack(spacing: Spacing.m) {
                            CoverMarquee(coverIDs: coverIDs, covers: covers, speed: FavoritesHeaderStyle.speed)
                            CoverMarquee(coverIDs: coverIDs.reversed(), covers: covers, speed: -FavoritesHeaderStyle.speed)
                            CoverMarquee(coverIDs: Array(coverIDs.dropFirst(coverIDs.count / 2) + coverIDs.prefix(coverIDs.count / 2)), covers: covers, speed: FavoritesHeaderStyle.speed * FavoritesHeaderStyle.thirdRowShare)
                        }
                        .rotationEffect(.degrees(FavoritesHeaderStyle.tilt))
                        .scaleEffect(FavoritesHeaderStyle.marqueeScale)
                        .opacity(FavoritesHeaderStyle.marqueeOpacity)
                        RadialGradient(
                            colors: [.pink.opacity(FavoritesHeaderStyle.glow), .clear],
                            center: .bottom, startRadius: 0, endRadius: FavoritesHeaderStyle.glowRadius
                        )
                        LinearGradient(
                            stops: [
                                .init(color: FavoritesHeaderStyle.night.opacity(FavoritesHeaderStyle.topShade), location: 0),
                                .init(color: .clear, location: 0.3),
                                .init(color: FavoritesHeaderStyle.plum.opacity(FavoritesHeaderStyle.bottomShade), location: 0.62),
                                .init(color: FavoritesHeaderStyle.plum, location: 1)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                    .clipped()
                    .background(alignment: .bottom) {
                        FavoritesHeaderStyle.night
                            .frame(height: FavoritesHeaderStyle.height + FavoritesHeaderStyle.overscroll)
                    }
                    .accessibilityHidden(true)
                }
            content
        }
        .frame(maxWidth: .infinity)
        .frame(height: FavoritesHeaderStyle.height)
        .environment(\.colorScheme, .dark)
    }
}

private enum FavoritesHeaderStyle {
    static let height: CGFloat = 520
    static let overscroll: CGFloat = 800
    static let speed: CGFloat = 18
    static let thirdRowShare: CGFloat = 0.7
    static let tilt: Double = -10
    static let marqueeScale: CGFloat = 1.25
    static let marqueeOpacity = 0.6
    static let glow = 0.55
    static let glowRadius: CGFloat = 360
    static let topShade = 0.55
    static let bottomShade = 0.85
    static let night = Color(red: 0.06, green: 0.02, blue: 0.06)
    static let plum = Color(red: 0.24, green: 0.03, blue: 0.15)
}

private struct CoverMarquee: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let speed: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tiles = repeated
        let cycle = CGFloat(tiles.count) * (Self.tileSide + Spacing.m)
        TimelineView(.animation(paused: reduceMotion || tiles.isEmpty)) { context in
            let travel = CGFloat(context.date.timeIntervalSinceReferenceDate) * speed
            let phase = travel.truncatingRemainder(dividingBy: max(cycle, 1))
            HStack(spacing: Spacing.m) {
                ForEach(Array((tiles + tiles).enumerated()), id: \.offset) { _, id in
                    CoverView(id: id, size: .grid, covers: covers)
                        .frame(width: Self.tileSide, height: Self.tileSide)
                        .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
                }
            }
            .offset(x: phase > 0 ? phase - cycle : phase)
        }
        .frame(height: Self.tileSide)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var repeated: [String] {
        guard !coverIDs.isEmpty else { return [] }
        let copies = Int((Self.minimumTiles + coverIDs.count - 1) / coverIDs.count)
        return Array(repeating: coverIDs, count: max(copies, 1)).flatMap { $0 }
    }

    private static let tileSide: CGFloat = 108
    private static let minimumTiles = 8
}

#endif
