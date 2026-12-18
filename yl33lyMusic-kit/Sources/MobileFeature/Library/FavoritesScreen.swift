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
    @AppStorage("mobileFavoritesOrder") private var storedOrder = Order.dateStarred.rawValue
    @AppStorage("mobileFavoritesShowsArtists") private var showsArtists = true
    @State private var arrangement = FavoritesArrangement()
    @State private var isReady = false
    @State private var heroHeight: CGFloat = 0
    @State private var isPastHero = false
    @State private var barFade = BarFade()
    @Environment(\.colorScheme) private var colorScheme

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
        .animation(Motion.standard, value: showsArtists)
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: rows.isEmpty ? [] : .top)
        .scrollEdgeEffectHidden(!rows.isEmpty && !isPastHero, for: .top)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
            let end = heroHeight * Self.heroTitleThreshold
            return min(max((scrolled - end + FavoritesHeaderMetric.fade) / FavoritesHeaderMetric.fade, 0), 1)
        } action: { _, progress in
            barFade.progress = progress
            if (progress >= 1) != isPastHero {
                isPastHero = progress >= 1
            }
        }
        .navigationTitle("Favorites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(rows.isEmpty || isPastHero ? nil : .dark, for: .navigationBar)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .principal) {
                    FavoritesBarTitle(fade: barFade, scheme: colorScheme)
                }
            }
            if !rows.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Toggle(isOn: $showsArtists) {
                        Label("Top Artists", systemImage: showsArtists ? "person.2.fill" : "person.2")
                    }
                    .disabled(arrangement.artists.count < Self.minimumArtists)
                    .modifier(BarFadeTint(fade: barFade, scheme: colorScheme))
                    Menu("Sort", systemImage: "line.3.horizontal.decrease") {
                        Picker("Sort By", selection: $storedOrder) {
                            ForEach(Order.allCases) { order in
                                Text(order.title).tag(order.rawValue)
                            }
                        }
                    }
                    .modifier(BarFadeTint(fade: barFade, scheme: colorScheme))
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
        FavoritesHeader(coverIDs: arrangement.coverIDs, covers: session.covers, fadeEnd: FavoritesHeaderMetric.height * (1 - Self.heroTitleThreshold)) {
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

    private static let heroTitleThreshold: CGFloat = 0.7
    private static let margin: CGFloat = Spacing.l + Spacing.xs
    private static let buttonsMaxWidth: CGFloat = 520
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

@Observable
private final class BarFade {
    var progress: CGFloat = 0
}

private struct FavoritesBarTitle: View {
    let fade: BarFade
    let scheme: ColorScheme

    var body: some View {
        Text("Favorites")
            .font(.headline)
            .lineLimit(1)
            .foregroundStyle(Color.white.mix(with: scheme == .dark ? .white : .black, by: fade.progress))
            .opacity(fade.progress)
            .offset(y: (1 - fade.progress) * Spacing.m)
            .accessibilityHidden(fade.progress < 1)
    }
}

private struct BarFadeTint: ViewModifier {
    let fade: BarFade
    let scheme: ColorScheme

    func body(content: Content) -> some View {
        content.tint(Color.white.mix(with: scheme == .dark ? .white : .black, by: fade.progress))
    }
}

private struct FavoritesHeader<Content: View>: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let fadeEnd: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: FavoritesHeaderMetric.height, alignment: .bottom)
            .background(alignment: .bottom) {
                FavoritesBackdrop(coverIDs: coverIDs, covers: covers, stretch: FavoritesHeaderMetric.stretch)
                    .frame(height: FavoritesHeaderMetric.height + FavoritesHeaderMetric.stretch)
            }
            .visualEffect { [fadeEnd] content, proxy in
                let bottom = proxy.frame(in: .global).maxY
                return content.opacity(min(max((bottom - fadeEnd) / FavoritesHeaderMetric.fade, 0), 1))
            }
            .environment(\.colorScheme, .dark)
    }
}

private enum FavoritesHeaderMetric {
    static let height: CGFloat = 400
    static let stretch: CGFloat = 800
    static let fade: CGFloat = 96
}

#endif
