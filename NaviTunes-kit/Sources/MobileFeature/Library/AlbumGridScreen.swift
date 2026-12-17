#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

struct AlbumGridScreen: View {
    nonisolated enum Scope: Hashable, Sendable {
        case all
        case artist(String)
        case genre(String)

        var artistKey: String? {
            if case .artist(let key) = self { key } else { nil }
        }
    }

    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case artist, name, year, dateAdded

        var id: String { rawValue }

        nonisolated func letterKey(_ album: AlbumRow) -> String? {
            switch self {
            case .artist: album.artistSort
            case .name: album.sortName
            case .year, .dateAdded: nil
            }
        }

        var title: String {
            switch self {
            case .artist: String(localized: "Artist")
            case .name: String(localized: "Album Name")
            case .year: String(localized: "Year")
            case .dateAdded: String(localized: "Recently Added")
            }
        }
    }

    let session: AppModel.Session
    let title: String
    let scope: Scope

    @AppStorage("mobileAlbumOrder") private var storedOrder = Order.artist.rawValue
    @State private var albums: [AlbumRow] = []
    @State private var sections: [LetterSection<AlbumRow>] = []
    @State private var isPastHero = false
    @State private var isReady = false

    private struct Inputs: Equatable {
        var revision: Int
        var order: String
    }

    private var order: Order { Order(rawValue: storedOrder) ?? .artist }
    private var playback: Playback { session.playback }

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.l, alignment: .top)
    ]

    var body: some View {
        ScrollViewReader { proxy in
            grid
                .overlay(alignment: .trailing) {
                    if sections.count > 1 {
                        LetterScrubber(letters: sections.map(\.letter)) { letter in
                            proxy.scrollTo(letter, anchor: .top)
                        }
                        .padding(.trailing, Spacing.xxs)
                    }
                }
        }
        .navigationTitle(heroCoverID == nil || isPastHero ? title : "")
        .navigationBarTitleDisplayMode(scope.artistKey == nil ? .automatic : .inline)
        .toolbar {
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
        .task(id: Inputs(revision: session.content.revision, order: storedOrder)) {
            let arranged = await Self.arrange(session.content.albums, scope: scope, order: order)
            albums = arranged.albums
            sections = arranged.sections
            isReady = true
        }
        .overlay {
            if isReady, albums.isEmpty {
                ContentUnavailableView("No Albums", systemImage: "square.stack")
            }
        }
    }

    private var heroCoverID: String? {
        scope.artistKey.flatMap { session.content.artistCovers.coverArt(artistKey: $0) }
    }

    private var grid: some View {
        ScrollView {
            if let coverID = heroCoverID {
                artistHero(coverID: coverID)
            } else if let key = scope.artistKey {
                artistHeader(key: key)
            }
            if scope != .all, !albums.isEmpty {
                PlayShuffleButtons(
                    play: { playback.playInOrder(scopeTrackIDs()) },
                    shuffle: { playback.playShuffled(scopeTrackIDs()) }
                )
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.s)
            }
            LazyVGrid(columns: Self.columns, spacing: Spacing.xl) {
                ForEach(albums) { album in
                    tile(album)
                        .id(anchors[album.id] ?? album.id)
                }
            }
            .padding(.leading, Spacing.l)
            .padding(.trailing, sections.count > 1 ? Spacing.l + LetterScrubber.width : Spacing.l)
            .padding(.bottom, Spacing.xl)
        }
        .ignoresSafeArea(.container, edges: heroCoverID == nil ? [] : .top)
        .scrollEdgeEffectHidden(heroCoverID != nil && !isPastHero, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > geometry.containerSize.width * Self.heroTitleThreshold
        } action: { _, isPast in
            isPastHero = isPast
        }
    }

    private func artistHero(coverID: String) -> some View {
        Color.clear
            .aspectRatio(Self.heroAspectRatio, contentMode: .fit)
            .overlay {
                CoverView(id: coverID, size: .large, covers: session.covers)
                    .aspectRatio(contentMode: .fill)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.5),
                                .init(color: .black.opacity(0.35), location: 0.78),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                    .visualEffect { content, proxy in
                        let y = proxy.frame(in: .scrollView(axis: .vertical)).minY
                        let height = max(proxy.size.height, 1)
                        return content
                            .scaleEffect(y > 0 ? (height + y) / height : 1, anchor: .top)
                            .offset(y: y > 0 ? -y : -y * Self.heroParallax)
                    }
            }
            .overlay(alignment: .bottomLeading) {
                Text(title.isEmpty ? String(localized: "Unknown Artist") : title)
                    .font(.largeTitle.weight(.bold))
                    .tracking(-0.6)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Spacing.l)
                    .padding(.bottom, Spacing.m)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.bottom, Spacing.m)
    }

    private static let heroAspectRatio: CGFloat = 1
    private static let heroParallax: CGFloat = 0.45
    private static let heroTitleThreshold: CGFloat = 0.75

    private func artistHeader(key: String) -> some View {
        VStack(spacing: Spacing.m) {
            ArtistImage(id: session.content.artistCovers.coverArt(artistKey: key), size: .large, covers: session.covers)
                .frame(width: CoverMetric.portrait, height: CoverMetric.portrait)
            Text(title.isEmpty ? String(localized: "Unknown Artist") : title)
                .font(.title2.weight(.semibold))
                .tracking(-0.4)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.xxl)
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.l)
    }

    private var anchors: [String: String] {
        Dictionary(uniqueKeysWithValues: sections.compactMap { section in
            section.items.first.map { ($0.id, section.letter) }
        })
    }

    private func tile(_ album: AlbumRow) -> some View {
        NavigationLink(value: MobileRoute.album(album.id)) {
            AlbumTile(album: album, covers: session.covers)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play", systemImage: "play") {
                playback.playInOrder(playback.albumTrackIDs(album.id))
            }
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                playback.playNext(playback.albumTrackIDs(album.id))
            }
            Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
                playback.enqueue(playback.albumTrackIDs(album.id))
            }
        }
    }

    private func scopeTrackIDs() -> [String] {
        let filter: TrackFilter
        switch scope {
        case .all: filter = TrackFilter()
        case .artist(let key): filter = TrackFilter(artistKey: key)
        case .genre(let name): filter = TrackFilter(genre: name)
        }
        return filter.apply(to: session.content.tracks).sorted(using: TrackSort(.album)).map(\.id)
    }

    @concurrent
    private nonisolated static func arrange(
        _ albums: [AlbumRow], scope: Scope, order: Order
    ) async -> (albums: [AlbumRow], sections: [LetterSection<AlbumRow>]) {
        let ordered = ordered(albums, scope: scope, order: order)
        guard scope == .all, let first = ordered.first, order.letterKey(first) != nil else { return (ordered, []) }
        let sections = LetterIndex.sections(ordered) { order.letterKey($0) ?? "" }
        return (sections.flatMap(\.items), sections)
    }

    private nonisolated static func ordered(_ albums: [AlbumRow], scope: Scope, order: Order) -> [AlbumRow] {
        let shown: [AlbumRow]
        switch scope {
        case .all: shown = albums
        case .artist(let key): shown = albums.filter { $0.artistKey == key }
        case .genre(let name): shown = albums.filter { $0.genres.contains(name) }
        }
        switch order {
        case .artist:
            return shown
        case .name:
            return shown.sorted { ($0.sortName, $0.id) < ($1.sortName, $1.id) }
        case .year:
            return shown.sorted { ($1.year, $0.sortName, $0.id) < ($0.year, $1.sortName, $1.id) }
        case .dateAdded:
            return shown.sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
        }
    }
}
#endif

