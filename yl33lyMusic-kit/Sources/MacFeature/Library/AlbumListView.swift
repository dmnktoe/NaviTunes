#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct AlbumsView: View {
    let session: AppModel.Session
    let section: BrowseSection

    @AppStorage private var mode: BrowseViewMode
    @State private var flowTarget: String?

    init(session: AppModel.Session, section: BrowseSection = .albums) {
        self.session = session
        self.section = section
        _mode = AppStorage(section)
    }

    var body: some View {
        let filter = TrackFilter(compilationsOnly: section == .compilations)
        switch mode {
        case .grid:
            AlbumGridView(
                content: session.content, covers: session.covers, playback: session.playback, filter: filter, section: section,
                onReveal: reveal
            )
        case .list:
            AlbumListView(session: session, filter: filter, section: section, onReveal: reveal)
        case .coverFlow:
            CoverFlowView(session: session, target: $flowTarget, filter: filter, section: section, onReveal: reveal)
        }
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }
}

struct AlbumListView: View {
    let session: AppModel.Session
    let filter: TrackFilter
    let onReveal: (BrowserSelection) -> Void

    @Environment(\.openLibraryPage) private var openPage
    @AppStorage private var stripes: Bool

    @State private var rows: [AlbumRow] = []
    @State private var selection = Set<AlbumRow.ID>()
    @AppStorage private var savedSort: String

    private enum SortColumn: String, CaseIterable {
        case title, artist, year, songCount, duration

        var comparator: KeyPathComparator<AlbumRow> {
            switch self {
            case .title: KeyPathComparator(\.sortName)
            case .artist: KeyPathComparator(\.artistSort)
            case .year: KeyPathComparator(\.year)
            case .songCount: KeyPathComparator(\.songCount)
            case .duration: KeyPathComparator(\.duration)
            }
        }
    }

    private var sortOrder: Binding<[KeyPathComparator<AlbumRow>]> {
        Binding {
            savedSort.split(separator: ",").compactMap { token in
                let descending = token.hasPrefix("-")
                let name = String(descending ? token.dropFirst() : token)
                guard var comparator = SortColumn(rawValue: name)?.comparator else { return nil }
                comparator.order = descending ? .reverse : .forward
                return comparator
            }
        } set: { comparators in
            savedSort = comparators.compactMap { comparator -> String? in
                guard let column = SortColumn.allCases.first(where: { $0.comparator.keyPath == comparator.keyPath }) else {
                    return nil
                }
                return (comparator.order == .reverse ? "-" : "") + column.rawValue
            }.joined(separator: ",")
        }
    }

    init(session: AppModel.Session, filter: TrackFilter, section: BrowseSection, onReveal: @escaping (BrowserSelection) -> Void) {
        self.session = session
        self.filter = filter
        self.onReveal = onReveal
        _savedSort = AppStorage(wrappedValue: "", section.displayKey("albumListSort"))
        _stripes = AppStorage(wrappedValue: true, section.displayKey(SettingsKey.trackRowStripes))
        _rows = State(initialValue: filter.apply(to: session.content.albums))
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }

    var body: some View {
        Group {
            if rows.isEmpty, filter.compilationsOnly, content.isLoaded {
                NoCompilationsView()
            } else if rows.isEmpty {
                LibraryEmptyState(search: "", isFiltered: !filter.isEmpty)
            } else {
                table
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: content.revision, initial: true) { arrange() }
        .onChange(of: savedSort) { arrange() }
        .onChange(of: filter) { arrange() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status)
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: sortOrder) {
            TableColumn("Album", value: \.sortName) { album in
                AlbumListTitle(
                    album: album, covers: session.covers,
                    isCurrent: playback.track?.albumID == album.id, isPlaying: playback.isPlaying,
                    open: { open(album) }
                )
                .background(OverlayScroller())
            }
            .width(min: Metric.titleMinimum, ideal: Metric.titleIdeal)
            TableColumn("Artist", value: \.artistSort) { album in
                if album.artist.isEmpty {
                    Text("Unknown Artist")
                        .foregroundStyle(.secondary)
                } else {
                    Button { showArtist(of: album) } label: { Text(verbatim: album.artist) }
                        .buttonStyle(.plainLink)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .width(min: Metric.artistMinimum, ideal: Metric.artistIdeal)
            TableColumn("Year", value: \.year) { album in
                Text(album.year > 0 ? String(album.year) : "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: Metric.numberMinimum, ideal: Metric.numberIdeal, max: Metric.numberMaximum)
            TableColumn("Songs", value: \.songCount) { album in
                Text(album.songCount.formatted())
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: Metric.numberMinimum, ideal: Metric.numberIdeal, max: Metric.numberMaximum)
            .alignment(.trailing)
            TableColumn("Time", value: \.duration) { album in
                Text(Formats.trackTime(seconds: album.duration))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: Metric.numberMinimum, ideal: Metric.timeIdeal, max: Metric.numberMaximum)
            .alignment(.trailing)
            TableColumn("Genre") { album in
                Text(album.genres.joined(separator: ", "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: Metric.artistMinimum, ideal: Metric.genreIdeal)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: stripes))
        .scrollIndicators(.hidden, axes: .horizontal)
        .symbolContextMenu(forSelectionType: AlbumRow.ID.self) { ids in
            menu(for: ids)
        } primaryAction: { ids in
            let chosen = albums(ids)
            if chosen.count == 1, let album = chosen.first {
                open(album)
            } else {
                PagePlayback.play(trackIDs(chosen), with: playback)
            }
        }
    }

    @ViewBuilder
    private func menu(for ids: Set<AlbumRow.ID>) -> some View {
        let chosen = albums(ids)
        if !chosen.isEmpty {
            Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(trackIDs(chosen), with: playback) }
            Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(trackIDs(chosen), with: playback) }
            Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(trackIDs(chosen)) }
            Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(trackIDs(chosen)) }
            if chosen.count == 1, let album = chosen.first {
                Divider()
                Button("Show Album", systemImage: TrackMenuIcon.album) { open(album) }
                Button("Show Artist", systemImage: TrackMenuIcon.artist) { showArtist(of: album) }
                Button("Show Songs", systemImage: "music.note.list") { onReveal(BrowserSelection(artistKey: album.artistKey, albumID: album.id)) }
            }
        }
    }

    private func arrange() {
        let albums = filter.apply(to: content.albums)
        rows = sortOrder.wrappedValue.isEmpty ? albums : albums.sorted(using: sortOrder.wrappedValue)
    }

    private func albums(_ ids: Set<AlbumRow.ID>) -> [AlbumRow] {
        rows.filter { ids.contains($0.id) }
    }

    private func trackIDs(_ albums: [AlbumRow]) -> [String] {
        albums.flatMap { playback.albumTrackIDs($0.id) }
    }

    private func open(_ album: AlbumRow) {
        if let openPage {
            openPage(.album(album.id))
        } else {
            onReveal(BrowserSelection(artistKey: album.artistKey, albumID: album.id))
        }
    }

    private func showArtist(of album: AlbumRow) {
        if let openPage {
            openPage(.artist(album.artistKey))
        } else {
            onReveal(BrowserSelection(artistKey: album.artistKey))
        }
    }

    private var status: String {
        guard content.isLoaded else { return String(localized: "Loading Library…") }
        let shown = rows.count
        if selection.count > 1 {
            return String(localized: "\(selection.count.formatted()) of \(shown.formatted()) albums selected")
        }
        let albums = shown == 1 ? String(localized: "1 album") : String(localized: "\(shown.formatted()) albums")
        guard filter.isEmpty else { return albums }
        return albums + ", " + Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize)
    }

    private enum Metric {
        static let titleMinimum: CGFloat = 180
        static let titleIdeal: CGFloat = 320
        static let artistMinimum: CGFloat = 100
        static let artistIdeal: CGFloat = 200
        static let genreIdeal: CGFloat = 140
        static let numberMinimum: CGFloat = 44
        static let numberIdeal: CGFloat = 52
        static let timeIdeal: CGFloat = 64
        static let numberMaximum: CGFloat = 90
    }
}

struct NoCompilationsView: View {
    var body: some View {
        ContentUnavailableView(
            "No Compilations", systemImage: "person.2.crop.square.stack",
            description: Text("Albums marked as compilations appear here.")
        )
    }
}

private struct AlbumListTitle: View {
    let album: AlbumRow
    let covers: CoverArtCache
    let isCurrent: Bool
    let isPlaying: Bool
    let open: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            CoverView(id: album.coverArt, size: .thumbnail, covers: covers)
                .frame(width: CoverMetric.accessory, height: CoverMetric.accessory)
                .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
            Button(action: open) {
                Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
            }
            .buttonStyle(.plainLink)
            .fontWeight(.medium)
            .lineLimit(1)
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                    .accessibilityLabel(isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"))
            }
        }
        .padding(.vertical, Spacing.xxs)
        .help(Text(verbatim: "\(album.name) – \(album.artist)"))
    }
}
#endif
