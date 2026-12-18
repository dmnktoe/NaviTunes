#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistCardsView: View {
    let session: AppModel.Session
    let artists: [ColumnBrowser.Artist]
    @Binding var showFeaturedOnlyArtists: Bool
    let onReveal: (BrowserSelection) -> Void

    @Environment(\.openLibraryPage) private var openPage
    @AppStorage(SettingsKey.albumGridCoverSize) private var coverSize = CoverSizes.gridStandard
    @State private var width: CGFloat = 0

    private static let spacing = Spacing.xl
    private static let margin = Spacing.xl

    private var content: LibraryContent { session.content }

    private var columns: [GridItem] {
        let count = max(1, Int((width - Self.margin * 2 + Self.spacing) / (coverSize + Self.spacing)))
        return Array(repeating: GridItem(.flexible(minimum: 40), spacing: Self.spacing, alignment: .top), count: count)
    }

    var body: some View {
        Group {
            if artists.isEmpty {
                LibraryEmptyState(search: "", isFiltered: false)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: Self.spacing) {
                        Section {
                            ForEach(artists) { artist in
                                ArtistCard(
                                    name: artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name,
                                    albumCount: content.browser.albumCount(artistKey: artist.id),
                                    coverID: content.artistCovers.coverArt(artistKey: artist.id), covers: session.covers,
                                    open: { open(artist.id) },
                                    play: { PagePlayback.play(trackIDs(artist.id), with: session.playback) }
                                )
                                .symbolContextMenu { menu(artist.id) }
                            }
                        } header: {
                            PageHeadline(title: String(localized: "Artists"))
                        }
                    }
                    .background(LegacyScroller())
                    .padding(Self.margin)
                    .animation(.snappy(duration: 0.34), value: coverSize)
                    .opacity(width > 0 ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(
                text: StatusBar.artistCount(artists.count, isLoaded: content.isLoaded), tools: .albumGrid,
                showFeaturedOnlyArtists: $showFeaturedOnlyArtists
            )
        }
    }

    @ViewBuilder
    private func menu(_ key: String) -> some View {
        let playback = session.playback
        Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(trackIDs(key), with: playback) }
        Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(trackIDs(key), with: playback) }
        Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(trackIDs(key)) }
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(trackIDs(key)) }
        Divider()
        Button("Show Artist", systemImage: TrackMenuIcon.artist) { open(key) }
        Button("Show Songs", systemImage: "music.note.list") { onReveal(BrowserSelection(artistKey: key)) }
    }

    private func open(_ key: String) {
        if let openPage {
            openPage(.artist(key))
        } else {
            onReveal(BrowserSelection(artistKey: key))
        }
    }

    private func trackIDs(_ key: String) -> [String] {
        guard let artist = Discography.artist(key: key, albums: content.albums, tracks: content.tracks) else { return [] }
        let albums = Discography.albums(of: artist, albums: content.albums, tracks: content.tracks).all
        return Discography.tracks(of: artist, albums: albums, tracks: content.tracks).map(\.id)
    }
}

private struct ArtistCard: View {
    let name: String
    let albumCount: Int
    let coverID: String?
    let covers: CoverArtCache
    let open: () -> Void
    let play: () -> Void

    @State private var isHovered = false

    private var albums: String {
        albumCount == 1 ? String(localized: "1 album") : String(localized: "\(albumCount.formatted()) albums")
    }

    var body: some View {
        Button(action: open) {
            VStack(spacing: Spacing.s) {
                ArtistImage(id: coverID, size: .grid, covers: covers)
                    .elevation(.tile)
                    .overlay(alignment: .bottomTrailing) {
                        if isHovered {
                            CoverPlayButton(String(localized: "Play \(name)"), action: play)
                                .allowsWindowActivationEvents(true)
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                                .help(Text("Play \(name)"))
                        }
                    }
                VStack(spacing: Spacing.xxs) {
                    Button(action: open) {
                        Text(verbatim: name)
                    }
                    .buttonStyle(.plainLink)
                    .font(AlbumNameLinks.titleFont)
                    Text(albums)
                        .font(AlbumNameLinks.artistFont)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: isHovered)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: name))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(albums))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: Text("Play"), play)
    }
}
#endif
