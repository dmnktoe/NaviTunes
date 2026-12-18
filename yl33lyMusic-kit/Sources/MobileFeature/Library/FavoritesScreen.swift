#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct FavoritesScreen: View {
    typealias Order = FavoritesArrangement.Order

    let session: AppModel.Session

    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(AppModel.self) private var app
    @AppStorage("mobileFavoritesOrder") private var storedOrder = Order.dateStarred.rawValue
    @AppStorage("mobileFavoritesShowsArtists") private var showsArtists = true
    @State private var arrangement = FavoritesArrangement()
    @State private var isReady = false
    @State private var heroHeight: CGFloat = 0
    @State private var isPastHero = false
    @State private var pull: CGFloat = 0
    @State private var isRefreshing = false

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
                    if showsArtists, arrangement.artists.count >= Self.minimumArtists {
                        artistShelf
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .transition(.opacity.combined(with: .move(edge: .top)))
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
        .refreshable {
            isRefreshing = true
            await app.refreshAndWait()
            isRefreshing = false
        }
        .ignoresSafeArea(.container, edges: rows.isEmpty ? [] : .top)
        .scrollEdgeEffectHidden(!rows.isEmpty && !isPastHero, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > heroHeight * Self.heroTitleThreshold
        } action: { _, isPast in
            isPastHero = isPast
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(-(geometry.contentOffset.y + geometry.contentInsets.top), 0)
        } action: { _, pulled in
            pull = pulled
        }
        .navigationTitle("Favorites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(rows.isEmpty || isPastHero ? nil : .dark, for: .navigationBar)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .principal) {
                    HeroBarTitle(title: String(localized: "Favorites"), isShown: isPastHero)
                }
            }
            if isRefreshing || app.isSynchronizing {
                ToolbarItem(placement: .topBarLeading) {
                    ProgressView()
                        .tint(isPastHero ? nil : Color.white)
                        .accessibilityLabel("Sync Library")
                }
            }
            if !rows.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Toggle(isOn: $showsArtists.animation(Motion.standard)) {
                        Label("Top Artists", systemImage: showsArtists ? "person.2.fill" : "person.2")
                    }
                    .disabled(arrangement.artists.count < Self.minimumArtists)
                    .tint(isPastHero ? nil : Color.white)
                    Menu("Sort", systemImage: "line.3.horizontal.decrease") {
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
            let arranged = await FavoritesArrangement.arrange(session.content.tracks, order: order)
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
        FavoritesHeader(coverIDs: arrangement.coverIDs, covers: session.covers, pull: pull) {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Favorites")
                        .font(.largeTitle.weight(.bold))
                        .tracking(-0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: [
                        Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")),
                        Formats.totalDuration(seconds: arrangement.duration)
                    ].joined(separator: " · "))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                PlayShuffleButtons(
                    emphasis: .neutral,
                    isPlaying: playback.isPlaying(fromAnyOrderOf: rows.map(\.id)) && playback.isPlaying,
                    play: {
                        if playback.isPlaying(fromAnyOrderOf: rows.map(\.id)) {
                            playback.togglePlayPause()
                        } else {
                            playback.playInOrder(rows.map(\.id))
                        }
                    },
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

    private static let margin: CGFloat = Spacing.l + Spacing.xs
    private static let buttonsMaxWidth: CGFloat = 520
    private static let heroTitleThreshold: CGFloat = 0.7
    private static let minimumArtists = 3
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
    let pull: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .background(alignment: .bottom) {
                    FavoritesBackdrop(coverIDs: coverIDs, covers: covers, reach: pull)
                        .frame(height: FavoritesHeaderMetric.height + pull)
                        .background(alignment: .bottom) {
                            FavoritesBackdrop.night
                                .frame(height: FavoritesHeaderMetric.height + FavoritesHeaderMetric.overscroll)
                        }
                }
            content
        }
        .frame(maxWidth: .infinity)
        .frame(height: FavoritesHeaderMetric.height)
        .environment(\.colorScheme, .dark)
    }
}

private enum FavoritesHeaderMetric {
    static let height: CGFloat = 400
    static let overscroll: CGFloat = 800
}

#endif
