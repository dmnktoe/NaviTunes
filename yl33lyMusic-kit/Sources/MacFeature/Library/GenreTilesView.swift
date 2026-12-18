#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct GenreTilesView: View {
    let session: AppModel.Session
    let onReveal: (BrowserSelection) -> Void

    @Environment(\.openLibraryPage) private var openPage
    @State private var tiles: [GenreTile] = []
    @State private var isReady = false

    private static let tileMinimum: CGFloat = 200
    private static let columns = [GridItem(.adaptive(minimum: tileMinimum), spacing: Spacing.xl, alignment: .top)]

    private var content: LibraryContent { session.content }

    var body: some View {
        Group {
            if isReady, content.isLoaded, !content.albums.isEmpty, tiles.isEmpty {
                ContentUnavailableView("No Genres", systemImage: "guitars")
            } else if tiles.isEmpty {
                LibraryEmptyState(search: "", isFiltered: false)
            } else {
                ScrollView {
                    LazyVGrid(columns: Self.columns, spacing: Spacing.xl) {
                        Section {
                            ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                                GenreTileButton(
                                    tile: tile, color: GenreTileView.color(at: index), covers: session.covers,
                                    open: { open(tile.name) },
                                    play: { PagePlayback.play(GenrePageView.trackIDs(of: tile.name, in: content.tracks), with: session.playback) }
                                )
                                .symbolContextMenu { menu(tile.name) }
                            }
                        } header: {
                            PageHeadline(title: String(localized: "Genres"))
                        }
                    }
                    .background(LegacyScroller())
                    .padding(Spacing.xl)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: content.revision) {
            guard content.isLoaded else { return }
            let arranged = await GenreTile.tiles(genres: content.browser.genres, albums: content.albums)
            guard !Task.isCancelled else { return }
            tiles = arranged
            isReady = true
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status)
        }
    }

    @ViewBuilder
    private func menu(_ genre: String) -> some View {
        let playback = session.playback
        let ids = { GenrePageView.trackIDs(of: genre, in: content.tracks) }
        Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(ids(), with: playback) }
        Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(ids(), with: playback) }
        Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids()) }
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids()) }
        Divider()
        Button("Show Songs", systemImage: "music.note.list") { open(genre) }
    }

    private func open(_ genre: String) {
        if let openPage {
            openPage(.genre(genre))
        } else {
            onReveal(BrowserSelection(genre: genre))
        }
    }

    private var status: String {
        guard content.isLoaded else { return String(localized: "Loading Library…") }
        guard isReady else { return "" }
        let count = tiles.count
        return count == 1 ? String(localized: "1 genre") : String(localized: "\(count.formatted()) genres")
    }
}

private struct GenreTileButton: View {
    let tile: GenreTile
    let color: Color
    let covers: CoverArtCache
    let open: () -> Void
    let play: () -> Void

    @State private var isHovered = false

    private static let hoverScale = 1.02

    var body: some View {
        Button(action: open) {
            GenreTileView(genre: tile, color: color, covers: covers)
                .elevation(.tile)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if isHovered {
                CoverPlayButton(String(localized: "Play \(tile.name)"), action: play)
                    .allowsWindowActivationEvents(true)
                    .padding(Spacing.s)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                    .help(Text("Play \(tile.name)"))
            }
        }
        .scaleEffect(isHovered ? Self.hoverScale : 1)
        .animation(Motion.quick, value: isHovered)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: tile.name))
    }
}
struct PageHeadline: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.largeTitle.weight(.bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
#endif
