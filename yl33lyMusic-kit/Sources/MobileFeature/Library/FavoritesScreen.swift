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
        .background { FavoritesBackdrop() }
        .navigationTitle("Favorites")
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
        VStack(spacing: Spacing.l) {
            FavoritesArtwork(coverIDs: arrangement.coverIDs, covers: session.covers)
                .padding(.top, Spacing.m)
            VStack(spacing: Spacing.xs) {
                Text(Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")))
                    .font(.title3.weight(.semibold))
                    .tracking(-0.3)
                Text(verbatim: Formats.totalDuration(seconds: arrangement.duration))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            PlayShuffleButtons(
                emphasis: .neutral,
                play: { playback.playInOrder(rows.map(\.id)) },
                shuffle: { playback.playShuffled(rows.map(\.id)) }
            )
            .frame(maxWidth: Self.buttonsMaxWidth)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Self.margin)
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
    private static let minimumArtists = 3
    private nonisolated static let coverLimit = 3
    private nonisolated static let artistLimit = 12
}

// MARK: - Artwork

private struct FavoritesArtwork: View {
    let coverIDs: [String]
    let covers: CoverArtCache

    var body: some View {
        ZStack {
            if coverIDs.count > 2 {
                side(coverIDs[2], direction: 1)
            }
            if coverIDs.count > 1 {
                side(coverIDs[1], direction: -1)
            }
            CoverView(id: coverIDs.first, size: .large, covers: covers)
                .frame(width: Self.frontSize, height: Self.frontSize)
                .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
                .elevation(.artwork)
                .overlay(alignment: .bottomTrailing) { badge }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.frontSize)
        .padding(.bottom, Self.badgeOverhang)
        .accessibilityHidden(true)
    }

    private func side(_ id: String, direction: CGFloat) -> some View {
        CoverView(id: id, size: .grid, covers: covers)
            .frame(width: Self.sideSize, height: Self.sideSize)
            .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous)
                    .fill(.black.opacity(Self.sideDim))
            }
            .elevation(.tile)
            .rotationEffect(.degrees(Double(Self.tilt * direction)))
            .offset(x: Self.spread * direction, y: Self.drop)
    }

    private var badge: some View {
        Image(systemName: "heart.fill")
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: Self.badgeSize, height: Self.badgeSize)
            .background(
                LinearGradient(colors: [.pink, .red], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .circle
            )
            .overlay {
                Circle().strokeBorder(.white.opacity(Self.badgeRim), lineWidth: 1)
            }
            .elevation(.tile)
            .offset(x: Self.badgeOverhang, y: Self.badgeOverhang)
    }

    private static let frontSize: CGFloat = 184
    private static let sideSize: CGFloat = 148
    private static let spread: CGFloat = 76
    private static let drop: CGFloat = 6
    private static let tilt: CGFloat = 7
    private static let sideDim = 0.18
    private static let badgeSize: CGFloat = 48
    private static let badgeOverhang: CGFloat = 12
    private static let badgeRim = 0.3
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

private struct FavoritesBackdrop: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            LinearGradient(
                stops: [
                    .init(color: .pink.opacity(Self.glow), location: 0),
                    .init(color: .purple.opacity(Self.glow * Self.midShare), location: 0.55),
                    .init(color: .purple.opacity(0), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: Self.height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static let glow = 0.34
    private static let midShare = 0.4
    private static let height: CGFloat = 520
}
#endif
