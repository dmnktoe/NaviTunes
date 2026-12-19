#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI
import Tokens

struct AlbumGridView: View {
    let content: LibraryContent
    let covers: CoverArtCache
    let playback: Playback
    let filter: TrackFilter
    let section: BrowseSection
    let onReveal: (BrowserSelection) -> Void

    @Environment(\.openLibraryPage) private var openPage

    @AppStorage private var coverSize: Double

    @State private var size: CGSize = .zero

    init(
        content: LibraryContent, covers: CoverArtCache, playback: Playback, filter: TrackFilter,
        section: BrowseSection, onReveal: @escaping (BrowserSelection) -> Void
    ) {
        self.content = content
        self.covers = covers
        self.playback = playback
        self.filter = filter
        self.section = section
        self.onReveal = onReveal
        _coverSize = AppStorage(wrappedValue: CoverSizes.gridStandard, section.albumGridSizeKey)
    }

    private static let spacing: CGFloat = 20
    private static let margin: CGFloat = 24

    private var columnCount: Int {
        max(1, Int((size.width - Self.margin * 2 + Self.spacing) / (coverSize + Self.spacing)))
    }

    private var skeletonCount: Int {
        let count = CGFloat(columnCount)
        let tile = (size.width - Self.margin * 2 - Self.spacing * (count - 1)) / count
        let row = tile + AlbumCellMetric.textGap + AlbumCellMetric.captionHeight + Self.rowSpacing
        guard row > 0 else { return 0 }
        let rows = Int(((size.height - Self.margin) / row).rounded(.up))
        return columnCount * min(max(rows, 1), Self.skeletonRowLimit)
    }

    private static let rowSpacing: CGFloat = spacing + 2
    private static let skeletonRowLimit = 12

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 40), spacing: Self.spacing, alignment: .top), count: columnCount)
    }

    var body: some View {
        let albums = filter.apply(to: content.albums)
        Group {
            if albums.isEmpty, filter.compilationsOnly, content.isLoaded {
                NoCompilationsView()
            } else if albums.isEmpty {
                LibraryEmptyState(search: filter.search, isFiltered: !filter.isEmpty) {
                    AlbumGridSkeleton(columns: columns, count: skeletonCount, spacing: Self.rowSpacing, margin: Self.margin)
                        .opacity(size.width > 0 ? 1 : 0)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: Self.rowSpacing) {
                        Section {
                            ForEach(albums) { album in
                                let isCurrent = playback.track?.albumID == album.id
                                AlbumCell(
                                    album: album, covers: covers, isCurrent: isCurrent, isPlaying: isCurrent && playback.isPlaying,
                                    onPlay: {
                                        if isCurrent {
                                            playback.togglePlayPause()
                                        } else {
                                            playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
                                        }
                                    },
                                    onOpen: { show(.album(album.id), orReveal: album.selection) },
                                    onOpenArtist: { showArtist(of: album) }
                                )
                                    .onTapGesture { show(.album(album.id), orReveal: album.selection) }
                                    .overlay {
                                        AlbumCoverMenu(
                                            album: album, playback: playback, radius: AlbumCellMetric.coverRadius,
                                            showSongs: { onReveal(album.selection) },
                                            showArtist: { showArtist(of: album) }
                                        )
                                    }
                            }
                        } header: {
                            PageHeadline(title: filter.compilationsOnly ? String(localized: "Compilations") : String(localized: "Albums"))
                        }
                    }
                    .background(OverlayScroller())
                    .padding(Self.margin)
                    .animation(.snappy(duration: 0.34), value: coverSize)
                    .opacity(size.width > 0 ? 1 : 0)
                }
                .scrollEdgeEffectStyle(.hard, for: .top)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .animation(Motion.standard, value: albums.isEmpty)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status(albums.count), tools: .albumGrid, albumGridSize: $coverSize)
        }
    }

    private func show(_ page: LibraryPage, orReveal selection: BrowserSelection) {
        if let openPage {
            openPage(page)
        } else {
            onReveal(selection)
        }
    }

    private func showArtist(of album: AlbumRow) {
        show(.artist(album.artistKey), orReveal: BrowserSelection(artistKey: album.artistKey))
    }

    private func status(_ shown: Int) -> String {
        guard content.isLoaded else { return String(localized: "Loading Library…") }
        let albums = shown == 1 ? String(localized: "1 album") : String(localized: "\(shown.formatted()) albums")
        guard filter.isEmpty else { return albums }
        return albums + ", " + Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize)
    }
}

extension AlbumRow {
    fileprivate var selection: BrowserSelection {
        BrowserSelection(artistKey: artistKey, albumID: id)
    }
}

struct AlbumCoverMenu: NSViewRepresentable {
    let album: AlbumRow
    let playback: Playback
    let radius: CGFloat
    var showSongs: (() -> Void)?
    let showArtist: () -> Void

    func makeNSView(context: Context) -> MenuView { MenuView() }

    func updateNSView(_ view: MenuView, context: Context) {
        view.radius = radius
        view.build = makeMenu
    }

    private func makeMenu() -> NSMenu {
        let ids = playback.albumTrackIDs(album.id)
        let menu = NSMenu(title: album.name)
        menu.addItem(ActionMenuItem(String(localized: "Play"), systemImage: TrackMenuIcon.play) {
            playback.play(trackIDs: ids, startAt: 0)
        })
        menu.addItem(ActionMenuItem(String(localized: "Play Next"), systemImage: TrackMenuIcon.playNext) {
            playback.playNext(ids)
        })
        menu.addItem(ActionMenuItem(String(localized: "Add to Up Next"), systemImage: TrackMenuIcon.enqueue) {
            playback.enqueue(ids)
        })
        menu.addItem(.separator())
        if let showSongs {
            menu.addItem(ActionMenuItem(String(localized: "Show Songs"), systemImage: "music.note.list", handler: showSongs))
        }
        menu.addItem(ActionMenuItem(String(localized: "Show Artist"), systemImage: TrackMenuIcon.artist, handler: showArtist))
        return menu
    }

    final class MenuView: NSView {
        var build: (() -> NSMenu)?
        var radius: CGFloat = 0
        private var menuActive = false
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? { build?() }

        override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
            menuActive = true
            needsDisplay = true
        }

        override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
            menuActive = false
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            guard menuActive else { return }
            NSColor.controlAccentColor.setStroke()
            let rect = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.width)
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
            path.lineWidth = 2
            path.stroke()
        }
    }
}

private struct AlbumCell: View {
    let album: AlbumRow
    let covers: CoverArtCache
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void
    let onOpen: () -> Void
    let onOpenArtist: () -> Void

    @State private var isHovered = false


    private var buttonTitle: String {
        isCurrent && isPlaying ? String(localized: "Pause") : String(localized: "Play \(album.name)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AlbumCellMetric.textGap) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: AlbumCellMetric.coverRadius, style: .continuous))
                .elevation(.tile)
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 24)
                            .glassEffect(CoverPlayButton.glass, in: .capsule)
                            .padding(8)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .accessibilityLabel(isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isHovered {
                        CoverPlayButton(buttonTitle, isPlaying: isCurrent && isPlaying, action: onPlay)
                            .allowsWindowActivationEvents(true)
                            .padding(8)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .help(isCurrent && isPlaying ? String(localized: "Pause") : String(localized: "Play Album"))
                    }
                }
                .animation(.spring(duration: 0.25), value: isHovered)
                .animation(.spring(duration: 0.3), value: isCurrent)
                .onHover { isHovered = $0 }
                .pointerStyle(.link)

            AlbumNameLinks(
                album: album,
                openAlbum: onOpen, openArtist: onOpenArtist
            )
        }
        .contentShape(.rect)
        .help(Text(verbatim: "\(album.name) – \(album.artist)"))
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Show Artist"), onOpenArtist)
    }
}

private enum AlbumCellMetric {
    static let coverRadius: CGFloat = 6
    static let textGap: CGFloat = 6
    static let lineGap = Spacing.xxs
    static let captionHeight: CGFloat = 36
}

private struct AlbumGridSkeleton: View {
    let columns: [GridItem]
    let count: Int
    let spacing: CGFloat
    let margin: CGFloat

    var body: some View {
        ScrollView {
            grid
                .padding(margin)
        }
        .scrollDisabled(true)
        .skeletonShimmer()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading Library…"))
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(0..<count, id: \.self) { index in
                VStack(alignment: .leading, spacing: AlbumCellMetric.textGap) {
                    RoundedRectangle(cornerRadius: AlbumCellMetric.coverRadius, style: .continuous)
                        .fill(.quaternary)
                        .aspectRatio(1, contentMode: .fit)
                    VStack(alignment: .leading, spacing: AlbumCellMetric.lineGap) {
                        Text(verbatim: Self.titles[index % Self.titles.count])
                            .font(AlbumNameLinks.titleFont)
                        Text(verbatim: Self.artists[index % Self.artists.count])
                            .font(AlbumNameLinks.artistFont)
                    }
                    .lineLimit(1)
                    .redacted(reason: .placeholder)
                }
            }
        }
    }

    private static let titles = ["Album Title", "A Longer Album Name", "EP", "Self-Titled", "Live Session", "Greatest Hits", "Demos", "Second Record"]
    private static let artists = ["Artist", "Some Band", "Producer", "The Duo", "Singer Name"]
}

struct LibraryEmptyState<Loading: View>: View {
    let search: String
    let isFiltered: Bool
    @ViewBuilder let loading: Loading

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]

    var body: some View {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: search)
        } else if isFiltered {
            ContentUnavailableView("No Songs", systemImage: "music.note", description: Text("There are no songs for this selection."))
        } else if app.session?.content.isLoaded == false, let error = app.session?.content.loadError {
            ContentUnavailableView("Can’t Read Library", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
        } else if app.session?.content.isLoaded == false {
            loading
        } else if case .offline(let reason) = app.connection {
            ContentUnavailableView("Can’t Reach Server", systemImage: "wifi.slash", description: Text(reason))
        } else if app.connection == .unauthorized {
            ContentUnavailableView(
                "Sign-In Failed", systemImage: "lock",
                description: Text("Enter your password again under “Server” in the sidebar.")
            )
        } else if let error = app.syncError {
            ContentUnavailableView("Sync Failed", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if app.isSynchronizing || (states.first?.lastFullSync == nil && AppProfile.demoTrackCount == nil) {
            loading
        } else {
            ContentUnavailableView(
                "No Music", systemImage: "music.note",
                description: Text("No albums were found on the server.")
            )
        }
    }
}
extension LibraryEmptyState where Loading == ProgressView<Text, EmptyView> {
    init(search: String, isFiltered: Bool) {
        self.init(search: search, isFiltered: isFiltered) { ProgressView("Loading Library…") }
    }
}
#endif
