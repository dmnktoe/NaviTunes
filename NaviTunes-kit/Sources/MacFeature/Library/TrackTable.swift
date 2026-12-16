#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

// The song list table is an AppKit table (NSTableView) in a SwiftUI wrapper.
// Measured with 50,000 songs: the SwiftUI table blocks the interface for 1 to 2.5 seconds
// when re-sorting, because it diffs old and new rows. NSTableView only asks for the
// visible rows and stays responsive at any size.

/// A column of the song list.
struct TrackColumn {
    enum Kind {
        case text
        case number
        case rating
        case favorite
    }

    let field: TrackSortField
    let kind: Kind
    let width: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat
    var isHiddenByDefault = false

    static let all: [TrackColumn] = [
        TrackColumn(field: .title, kind: .text, width: 260, minWidth: 120, maxWidth: 2000),
        TrackColumn(field: .duration, kind: .number, width: 56, minWidth: 48, maxWidth: 90),
        TrackColumn(field: .artist, kind: .text, width: 180, minWidth: 80, maxWidth: 2000),
        TrackColumn(field: .album, kind: .text, width: 200, minWidth: 80, maxWidth: 2000),
        TrackColumn(field: .genre, kind: .text, width: 100, minWidth: 50, maxWidth: 600),
        TrackColumn(field: .rating, kind: .rating, width: 82, minWidth: 82, maxWidth: 100),
        TrackColumn(field: .playCount, kind: .number, width: 84, minWidth: 40, maxWidth: 120),
        TrackColumn(field: .favorite, kind: .favorite, width: 52, minWidth: 30, maxWidth: 70, isHiddenByDefault: true),
        TrackColumn(field: .year, kind: .number, width: 48, minWidth: 40, maxWidth: 70, isHiddenByDefault: true),
        TrackColumn(field: .trackNumber, kind: .number, width: 56, minWidth: 30, maxWidth: 80, isHiddenByDefault: true),
        TrackColumn(field: .albumArtist, kind: .text, width: 180, minWidth: 80, maxWidth: 2000, isHiddenByDefault: true),
        TrackColumn(field: .dateAdded, kind: .number, width: 90, minWidth: 70, maxWidth: 130, isHiddenByDefault: true),
        TrackColumn(field: .lastPlayed, kind: .number, width: 104, minWidth: 70, maxWidth: 130, isHiddenByDefault: true),
        TrackColumn(field: .bitRate, kind: .number, width: 84, minWidth: 60, maxWidth: 110, isHiddenByDefault: true),
        TrackColumn(field: .format, kind: .text, width: 56, minWidth: 44, maxWidth: 80, isHiddenByDefault: true),
        TrackColumn(field: .size, kind: .number, width: 72, minWidth: 56, maxWidth: 100, isHiddenByDefault: true),
    ]

    static func text(_ field: TrackSortField, _ row: TrackRow) -> String {
        switch field {
        case .title: row.title
        case .artist: row.artist
        case .album: row.album
        case .albumArtist: row.albumArtist
        case .genre: row.genre
        case .year: row.year > 0 ? String(row.year) : ""
        case .trackNumber: row.trackNumber > 0 ? String(row.trackNumber) : ""
        case .duration: Formats.trackTime(seconds: row.duration)
        case .playCount: row.playCount > 0 ? row.playCount.formatted() : ""
        case .dateAdded: Formats.date(row.dateAdded)
        case .lastPlayed: Formats.date(row.lastPlayed)
        case .bitRate: row.bitRate > 0 ? String(localized: "\(row.bitRate) kbps") : ""
        case .format: row.suffix.uppercased()
        case .size: Formats.size(bytes: row.size)
        case .rating, .favorite: ""
        }
    }
}

/// The current song, for the speaker icon in the list.
struct NowPlayingMark: Equatable {
    var id: TrackRow.ID
    var isPlaying: Bool
}

struct TrackTable: NSViewRepresentable {
    /// What the list can play.
    struct Actions {
        /// Double-click or Return: the list from this row on.
        var play: (_ row: Int) -> Void
        /// Only these songs.
        var playOnly: ([TrackRow.ID]) -> Void
        var playNext: ([TrackRow.ID]) -> Void
        var enqueue: ([TrackRow.ID]) -> Void
        /// Space bar.
        var togglePlayPause: () -> Void
    }

    /// What the table can also do when it shows a playlist.
    struct PlaylistEditing {
        /// Unique key per row: the same song can appear more than once in a playlist.
        var keys: [String]
        /// Position in the playlist, per row.
        var numbers: [Int]
        /// Smart playlists and other people's playlists cannot be changed.
        var canEdit: Bool
        /// Reordering only works in playlist order and without a search.
        var canReorder: Bool
        /// Moves rows before the target row (target row = row count: to the end).
        var move: (IndexSet, Int) -> Void
        var remove: (IndexSet) -> Void
    }

    /// Album list as in iTunes 9: an album's cover stands to the left of its songs.
    struct Artwork {
        let covers: CoverArtCache

        static let column = NSUserInterfaceItemIdentifier("artwork")
        /// Space around the cover: at the sides, and at the top and bottom.
        static let sidePadding: CGFloat = 15
        static let topPadding: CGFloat = 9

        static func columnWidth(cover: CGFloat) -> CGFloat { cover + 2 * sidePadding }

        /// Shorter albums get empty rows so the cover has room.
        static func minimumRows(cover: CGFloat, rowHeight: CGFloat) -> Int {
            Int(((cover + 2 * topPadding) / rowHeight).rounded(.up))
        }
        /// Only these sort orders keep an album's songs together.
        static let groupingFields: Set<TrackSortField> = [.album, .albumArtist, .artist, .year]
    }

    static let positionColumn = NSUserInterfaceItemIdentifier("position")

    let rows: [TrackRow]
    /// Changes with every change to `rows`; saves comparing the lists.
    let generation: Int
    /// Changes when the filter or sort order changed: the list then jumps to the selection or to the top.
    let layout: Int
    /// Keys of the selected rows: the song IDs, in playlists `PlaylistEditing.keys`.
    @Binding var selection: Set<String>
    /// `nil` is the playlist order.
    @Binding var sort: TrackSort?
    let content: LibraryContent
    let playlists: PlaylistsModel
    let onReveal: (BrowserSelection) -> Void
    /// Click on a row's stars: the new rating and the row's ID.
    let onRate: (Int, TrackRow.ID) -> Void
    let onStar: (Bool, TrackRow.ID) -> Void
    let nowPlaying: NowPlayingMark?
    let actions: Actions
    var playlist: PlaylistEditing?
    var artwork: Artwork?
    /// For “Download” and “Remove Download” in the context menu.
    var downloads: DownloadsModel?

    // View options, shared by all song lists.
    @AppStorage(SettingsKey.trackRowDensity, store: AppProfile.defaults) private var density = RowDensity.standard
    @AppStorage(SettingsKey.trackTextSize, store: AppProfile.defaults) private var textSize = RowTextSize.standard
    @AppStorage(SettingsKey.trackRowStripes, store: AppProfile.defaults) private var stripes = true
    @AppStorage(SettingsKey.trackRowLines, store: AppProfile.defaults) private var lines = false
    @AppStorage(SettingsKey.albumListCoverSize, store: AppProfile.defaults) private var coverSize = CoverSizes.listStandard

    fileprivate var appearance: TrackListAppearance {
        TrackListAppearance(density: density, textSize: textSize, stripes: stripes, lines: lines, coverSize: coverSize)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let table = TrackTableView()
        table.style = .inset
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.allowsColumnResizing = true
        table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setAccessibilityLabel(String(localized: "Songs"))

        if let artwork {
            let column = NSTableColumn(identifier: Artwork.column)
            column.title = ""
            column.resizingMask = []
            table.addTableColumn(column)
            coordinator.overlay = ArtworkOverlay(table: table, covers: artwork.covers)
        }
        coordinator.apply(appearance, to: table)

        if playlist != nil {
            let column = NSTableColumn(identifier: Self.positionColumn)
            column.title = ""
            column.width = 36
            column.minWidth = 28
            column.maxWidth = 64
            column.sortDescriptorPrototype = NSSortDescriptor(key: Self.positionColumn.rawValue, ascending: true)
            column.headerToolTip = String(localized: "Playlist Order")
            table.addTableColumn(column)
        }
        for spec in TrackColumn.all {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(spec.field.rawValue))
            column.title = spec.field.title
            column.width = spec.width
            column.minWidth = spec.minWidth
            column.maxWidth = spec.maxWidth
            column.isHidden = spec.isHiddenByDefault
            column.sortDescriptorPrototype = NSSortDescriptor(key: spec.field.rawValue, ascending: true)
            column.headerCell.alignment = spec.kind == .number ? .right : .left
            table.addTableColumn(column)
        }
        // The table remembers the width, order and visibility of its columns itself, separately per profile.
        let autosave = artwork != nil ? "AlbumList" : playlist == nil ? "TrackList" : "PlaylistTracks"
        table.autosaveName = autosave + (AppProfile.name.map { "." + $0 } ?? "")
        table.autosaveTableColumns = true

        table.dataSource = coordinator
        table.delegate = coordinator
        table.copyHandler = { [weak coordinator] in coordinator?.copySelection() }
        table.playHandler = { [weak coordinator] row in coordinator?.play(row: row) }
        table.spaceHandler = { [weak coordinator] in coordinator?.togglePlayPause() }
        table.deleteHandler = { [weak coordinator] in coordinator?.removeSelection() }
        table.canDelete = { [weak coordinator] in coordinator?.canRemove ?? false }
        // Songs can be dragged onto a playlist in the sidebar, and reordered within a playlist.
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        if playlist != nil {
            table.registerForDraggedTypes([TrackDrag.pasteboardType])
            table.draggingDestinationFeedbackStyle = .gap
        }
        table.target = coordinator
        table.doubleAction = #selector(Coordinator.rowDoubleClicked(_:))

        let menu = NSMenu()
        menu.delegate = coordinator
        table.menu = menu

        let headerMenu = NSMenu()
        headerMenu.delegate = coordinator
        for spec in TrackColumn.all where spec.field != .title {
            let item = ActionMenuItem(spec.field.title, key: spec.field.rawValue) { [weak table] in
                guard let column = table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(spec.field.rawValue)) else { return }
                column.isHidden.toggle()
                table?.fitColumns()
                ViewOptionsPresenter.shared.columnsRevision += 1
            }
            headerMenu.addItem(item)
        }
        table.headerView?.menu = headerMenu
        coordinator.headerMenu = headerMenu
        coordinator.table = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        coordinator.observeLayout(of: scroll)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.openPage = context.environment.openLibraryPage
        context.coordinator.update(self)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        private var parent: TrackTable
        private var rows: [TrackRow] = []
        private var keys: [String]?
        private var numbers: [Int] = []
        /// Rows currently being dragged out of this table.
        private var draggedRows = IndexSet()
        private var generation = -1
        private var layout = -1
        private var mark: NowPlayingMark?
        /// The table is being changed from here; its callbacks are then not a request from the user.
        private var isUpdating = false
        weak var table: TrackTableView?
        weak var headerMenu: NSMenu?
        /// “Show Album” and “Show Artist” open the pages; without it they show the songs in the list.
        var openPage: OpenLibraryPageAction?

        /// Album list: per table row the index of the song in `rows`, `-1` for an empty row. `nil` without groups.
        private var display: [Int]?
        /// Album list: per song its table row.
        private var tableRows: [Int] = []
        private var groupStarts = Set<Int>()
        fileprivate var overlay: ArtworkOverlay?

        /// The view options as the table currently shows them.
        private var appearance = TrackListAppearance()
        private var playingFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        private var textFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        private var numberFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        private static let accent = NSColor(named: "AccentColor") ?? .controlAccentColor
        private static let kinds = Dictionary(uniqueKeysWithValues: TrackColumn.all.map { ($0.field, $0.kind) })

        init(_ parent: TrackTable) {
            self.parent = parent
        }

        // MARK: - Syncing with SwiftUI

        func update(_ parent: TrackTable) {
            self.parent = parent
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }

            // New view options: the topmost visible song stays in place.
            let appearanceChanged = appearance != parent.appearance
            let anchor = appearanceChanged ? scrollAnchor(in: table) : nil
            if appearanceChanged { apply(parent.appearance, to: table) }

            let oldMark = mark
            mark = parent.nowPlaying
            if generation == parent.generation, !appearanceChanged, oldMark != mark {
                reloadTitles(of: [oldMark?.id, mark?.id])
            }

            if generation != parent.generation || appearanceChanged {
                if generation == -1 {
                    // Saved column widths often come from a window of a different width: fit once
                    // the table has its size. After that it keeps the columns fitting itself.
                    DispatchQueue.main.async { [weak table] in table?.fitColumns() }
                }
                let layoutChanged = layout != parent.layout
                generation = parent.generation
                layout = parent.layout
                rows = parent.rows
                keys = parent.playlist.flatMap { $0.keys.count == rows.count ? $0.keys : nil }
                numbers = parent.playlist?.numbers ?? []
                let groups = rebuildGroups()
                if let column = table.tableColumn(withIdentifier: Artwork.column), column.isHidden != (display == nil) {
                    column.isHidden = display == nil
                }
                table.reloadData()
                overlay?.reload(groups)
                select(parent.selection, in: table, scroll: layoutChanged)
                if let anchor, !layoutChanged { restore(anchor, in: table) }
            } else if selectedIDs(in: table) != parent.selection {
                select(parent.selection, in: table, scroll: false)
            }

            let descriptor = parent.sort.map { NSSortDescriptor(key: $0.field.rawValue, ascending: $0.order == .forward) }
                ?? NSSortDescriptor(key: TrackTable.positionColumn.rawValue, ascending: true)
            if table.sortDescriptors.first != descriptor {
                table.sortDescriptors = [descriptor]
            }
        }

        /// Sets row height, font, stripes, lines and the width of the artwork column.
        func apply(_ new: TrackListAppearance, to table: NSTableView) {
            appearance = new
            textFont = NSFont.systemFont(ofSize: new.fontSize)
            numberFont = NSFont.monospacedDigitSystemFont(ofSize: new.fontSize, weight: .regular)
            playingFont = NSFont.systemFont(ofSize: new.fontSize, weight: .semibold)
            table.rowHeight = new.rowHeight
            if parent.artwork == nil {
                table.usesAlternatingRowBackgroundColors = new.stripes
                table.gridStyleMask = new.lines ? .solidHorizontalGridLineMask : []
            } else if let column = table.tableColumn(withIdentifier: Artwork.column) {
                // In the album list the rows draw stripes and lines themselves, starting behind the cover.
                let width = Artwork.columnWidth(cover: new.coverSize)
                if column.width != width || column.minWidth != width {
                    column.minWidth = 10
                    column.maxWidth = width
                    column.width = width
                    column.minWidth = width
                    (table as? TrackTableView)?.fitColumns()
                }
            }
        }

        /// The topmost visible song and its distance from the top edge.
        private func scrollAnchor(in table: NSTableView) -> (track: Int, offset: CGFloat)? {
            let visible = table.visibleRect
            let range = table.rows(in: visible)
            guard range.length > 0 else { return nil }
            for row in range.location..<(range.location + range.length) {
                if let index = track(at: row) {
                    return (index, table.rect(ofRow: row).minY - visible.minY)
                }
            }
            return nil
        }

        private func restore(_ anchor: (track: Int, offset: CGFloat), in table: NSTableView) {
            guard anchor.track < rows.count else { return }
            let rect = table.rect(ofRow: tableRow(ofTrack: anchor.track))
            table.scroll(NSPoint(x: table.visibleRect.minX, y: rect.minY - anchor.offset))
        }

        /// Redraws the title cell of these songs when the speaker icon changes.
        private func reloadTitles(of ids: [String?]) {
            guard let table else { return }
            let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.title.rawValue))
            guard column >= 0 else { return }
            let changed = Set(ids.compactMap { $0 })
            guard !changed.isEmpty else { return }
            // In a playlist the song can appear more than once.
            var indexes = IndexSet()
            for (index, row) in rows.enumerated() where changed.contains(row.id) {
                indexes.insert(tableRow(ofTrack: index))
            }
            if !indexes.isEmpty {
                table.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: column))
            }
        }

        // MARK: - Album list

        private var rowCount: Int { display?.count ?? rows.count }

        /// The song in this table row; `nil` for empty rows of the album list.
        private func track(at row: Int) -> Int? {
            if let display {
                return row >= 0 && row < display.count && display[row] >= 0 ? display[row] : nil
            }
            return row >= 0 && row < rows.count ? row : nil
        }

        private func tableRow(ofTrack index: Int) -> Int {
            display == nil ? index : tableRows[index]
        }

        private func tracks(in indexes: IndexSet) -> [Int] {
            indexes.compactMap { track(at: $0) }
        }

        /// Groups consecutive songs of the same album and pads short albums with empty rows.
        private func rebuildGroups() -> [AlbumGroup] {
            guard parent.artwork != nil, let field = parent.sort?.field, Artwork.groupingFields.contains(field), !rows.isEmpty else {
                display = nil
                tableRows = []
                groupStarts = []
                return []
            }
            var display = [Int]()
            display.reserveCapacity(rows.count + rows.count / 2)
            var tableRows = [Int](repeating: 0, count: rows.count)
            var groups = [AlbumGroup]()
            let minimumRows = Artwork.minimumRows(cover: appearance.coverSize, rowHeight: appearance.rowHeight)
            var start = 0
            while start < rows.count {
                let album = rows[start].albumID ?? rows[start].album
                var end = start + 1
                while end < rows.count, (rows[end].albumID ?? rows[end].album) == album { end += 1 }
                let first = display.count
                for index in start..<end {
                    tableRows[index] = display.count
                    display.append(index)
                }
                display.append(contentsOf: repeatElement(-1, count: max(0, minimumRows - (end - start))))
                groups.append(AlbumGroup(firstRow: first, rowCount: display.count - first, coverID: rows[start].coverArt))
                start = end
            }
            self.display = display
            self.tableRows = tableRows
            groupStarts = Set(groups.map(\.firstRow))
            return groups
        }

        /// When the width of the clip view or the table changes, for example because the vertical scroller
        /// appears, the table takes out a leftover overflow again.
        @objc private func trimColumns() {
            table?.trimOverflow()
        }

        func observeLayout(of scroll: NSScrollView) {
            guard let table else { return }
            let center = NotificationCenter.default
            scroll.contentView.postsFrameChangedNotifications = true
            table.postsFrameChangedNotifications = true
            center.addObserver(self, selector: #selector(trimColumns), name: NSView.frameDidChangeNotification, object: scroll.contentView)
            center.addObserver(self, selector: #selector(trimColumns), name: NSView.frameDidChangeNotification, object: table)
            guard overlay != nil else { return }
            scroll.contentView.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(layoutArtwork), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
            center.addObserver(self, selector: #selector(layoutArtwork), name: NSView.frameDidChangeNotification, object: table)
            center.addObserver(self, selector: #selector(layoutArtwork), name: NSTableView.columnDidResizeNotification, object: table)
            center.addObserver(self, selector: #selector(layoutArtwork), name: NSTableView.columnDidMoveNotification, object: table)
        }

        @objc private func layoutArtwork() {
            overlay?.layout()
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            guard parent.artwork != nil else { return nil }
            let view = tableView.makeView(withIdentifier: AlbumRowView.identifier, owner: nil) as? AlbumRowView ?? AlbumRowView()
            view.startsGroup = display != nil && row > 0 && groupStarts.contains(row)
            view.isStriped = appearance.stripes && row % 2 == 1
            view.showsLine = appearance.lines
            let column = tableView.column(withIdentifier: Artwork.column)
            view.artworkEdge = display != nil && column >= 0 ? tableView.rect(ofColumn: column).maxX : 0
            return view
        }

        /// The artwork column stays in front.
        func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
            guard parent.artwork != nil else { return true }
            return columnIndex != 0 && newColumnIndex != 0
        }

        /// Empty rows cannot be selected; the arrow keys skip over them.
        func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
            guard let display else { return proposed }
            if proposed.count == 1, let row = proposed.first, track(at: row) == nil {
                let step = row >= tableView.selectedRow ? 1 : -1
                var next = row + step
                while next >= 0, next < display.count, display[next] < 0 { next += step }
                return next >= 0 && next < display.count ? IndexSet(integer: next) : tableView.selectedRowIndexes
            }
            return proposed.filteredIndexSet { self.track(at: $0) != nil }
        }

        // MARK: - Playback

        /// - Parameter row: Row of the table.
        func play(row: Int) {
            guard let index = track(at: row) else { return }
            parent.actions.play(index)
        }

        func togglePlayPause() {
            parent.actions.togglePlayPause()
        }

        @objc func rowDoubleClicked(_ sender: Any?) {
            guard let table, table.clickedRow >= 0 else { return }
            play(row: table.clickedRow)
        }

        /// The key of a song (index in `rows`) for the selection.
        private func key(_ index: Int) -> String {
            keys?[index] ?? rows[index].id
        }

        private func selectedIDs(in table: NSTableView) -> Set<String> {
            Set(tracks(in: table.selectedRowIndexes).map { key($0) })
        }

        /// Applies the selection (IDs) to the table rows. Anything no longer in the list drops out of the selection.
        private func select(_ ids: Set<String>, in table: NSTableView, scroll: Bool) {
            var indexes = IndexSet()
            if !ids.isEmpty {
                for index in rows.indices where ids.contains(key(index)) {
                    indexes.insert(tableRow(ofTrack: index))
                }
            }
            if table.selectedRowIndexes != indexes {
                table.selectRowIndexes(indexes, byExtendingSelection: false)
            }
            if scroll {
                table.scrollRowToVisible(indexes.first ?? 0)
            }
            if indexes.count != ids.count {
                let visible = Set(tracks(in: indexes).map { key($0) })
                // Not in the middle of the view update.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.selection == ids else { return }
                    self.parent.selection = visible
                }
            }
        }

        // MARK: - Rows

        func numberOfRows(in tableView: NSTableView) -> Int { rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            // Empty rows and the artwork column stay empty; the covers float above them.
            guard let tableColumn, let index = track(at: row), tableColumn.identifier != Artwork.column else { return nil }
            if tableColumn.identifier == TrackTable.positionColumn {
                let cell = tableView.makeView(withIdentifier: TextCell.identifier, owner: nil) as? TextCell ?? TextCell()
                cell.label.stringValue = index < numbers.count ? String(numbers[index]) : ""
                cell.label.alignment = .right
                cell.label.font = numberFont
                cell.textColor = .secondaryLabelColor
                cell.setIcon(nil, label: nil)
                return cell
            }
            guard let field = TrackSortField(rawValue: tableColumn.identifier.rawValue) else { return nil }
            let item = rows[index]
            switch Self.kinds[field] ?? .text {
            case .rating:
                let cell = tableView.makeView(withIdentifier: RatingCell.identifier, owner: nil) as? RatingCell ?? RatingCell()
                cell.control.rating = item.rating
                cell.control.onChange = { [weak self] rating in self?.parent.onRate(rating, item.id) }
                return cell
            case .favorite:
                let cell = tableView.makeView(withIdentifier: FavoriteCell.identifier, owner: nil) as? FavoriteCell ?? FavoriteCell()
                cell.control.isStarred = item.isStarred
                cell.control.onChange = { [weak self] starred in self?.parent.onStar(starred, item.id) }
                return cell
            case .text, .number:
                let cell = tableView.makeView(withIdentifier: TextCell.identifier, owner: nil) as? TextCell ?? TextCell()
                let isNumber = Self.kinds[field] == .number
                cell.label.stringValue = TrackColumn.text(field, item)
                cell.label.alignment = isNumber ? .right : .left
                // The title leads, the other columns recede; the current song carries the app's accent color.
                if field == .title, let mark, mark.id == item.id {
                    cell.label.font = playingFont
                    cell.textColor = Self.accent
                    cell.setIcon(
                        mark.isPlaying ? "speaker.wave.2.fill" : "speaker.fill", label: mark.isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"),
                        animated: mark.isPlaying
                    )
                } else {
                    cell.label.font = isNumber ? numberFont : textFont
                    cell.textColor = field == .title ? .labelColor : .secondaryLabelColor
                    cell.setIcon(nil, label: nil)
                }
                return cell
            }
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            guard let index = track(at: row) else { return nil }
            // Typing jumps within the sorted column if it holds text, otherwise by title.
            switch parent.sort?.field {
            case .artist: return rows[index].artist
            case .album: return rows[index].album
            case .albumArtist: return rows[index].albumArtist
            case .genre: return rows[index].genre
            default: return rows[index].title
            }
        }

        // MARK: - Table callbacks

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            let ids = selectedIDs(in: table)
            if parent.selection != ids {
                parent.selection = ids
            }
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isUpdating, let descriptor = tableView.sortDescriptors.first else { return }
            if descriptor.key == TrackTable.positionColumn.rawValue {
                parent.sort = nil
            } else if let field = descriptor.key.flatMap(TrackSortField.init) {
                parent.sort = TrackSort(field, order: descriptor.ascending ? .forward : .reverse)
            }
        }

        // MARK: - Dragging and removing

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard let index = track(at: row) else { return nil }
            let item = NSPasteboardItem()
            item.setString(rows[index].id, forType: TrackDrag.pasteboardType)
            return item
        }

        func tableView(
            _ tableView: NSTableView, draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
        ) {
            draggedRows = IndexSet(tracks(in: rowIndexes))
            parent.playlists.draggedTrackIDs = draggedRows.map { rows[$0].id }
        }

        func tableView(
            _ tableView: NSTableView, draggingSession session: NSDraggingSession,
            endedAt screenPoint: NSPoint, operation: NSDragOperation
        ) {
            draggedRows = IndexSet()
            // The destination already read the songs on drop.
            DispatchQueue.main.async { [playlists = parent.playlists] in playlists.draggedTrackIDs = [] }
        }

        func tableView(
            _ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
            proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard let playlist = parent.playlist, playlist.canEdit, playlist.canReorder, !draggedRows.isEmpty,
                  (info.draggingSource as? NSTableView) === tableView else { return [] }
            if dropOperation == .on {
                tableView.setDropRow(row, dropOperation: .above)
            }
            return .move
        }

        func tableView(
            _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
            row: Int, dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard let playlist = parent.playlist, playlist.canEdit, playlist.canReorder, !draggedRows.isEmpty else { return false }
            playlist.move(draggedRows, min(max(row, 0), rows.count))
            return true
        }

        var canRemove: Bool {
            guard let table, let playlist = parent.playlist else { return false }
            return playlist.canEdit && !table.selectedRowIndexes.isEmpty
        }

        /// Delete key and Edit > Delete: removes the selection from the playlist.
        func removeSelection() {
            guard canRemove, let table else { return }
            parent.playlist?.remove(IndexSet(tracks(in: table.selectedRowIndexes)))
        }

        func copySelection() {
            guard let table else { return }
            let selected = tracks(in: table.selectedRowIndexes).map { rows[$0] }
            guard !selected.isEmpty else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Self.clipboardText(selected), forType: .string)
        }

        private static func clipboardText(_ rows: [TrackRow]) -> String {
            rows.map { "\($0.artist) – \($0.title)" }.joined(separator: "\n")
        }

        // MARK: - Menus

        func menuNeedsUpdate(_ menu: NSMenu) {
            if menu === headerMenu {
                for item in menu.items {
                    guard let key = (item.representedObject as? MenuAction)?.key,
                          let column = table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(key)) else { continue }
                    item.state = column.isHidden ? .off : .on
                }
                return
            }

            menu.removeAllItems()
            guard let table else { return }
            // A right-click on an unselected row means only that row, otherwise the whole selection.
            var indexes = table.selectedRowIndexes
            if table.clickedRow >= 0, !indexes.contains(table.clickedRow) {
                indexes = IndexSet(integer: table.clickedRow)
            }
            let targetIndexes = tracks(in: indexes)
            let targets = targetIndexes.map { rows[$0] }
            guard !targets.isEmpty else { return }
            let ids = targets.map(\.id)
            let content = parent.content
            let reveal = parent.onReveal
            let openPage = self.openPage
            let actions = parent.actions
            let playlists = parent.playlists
            let targetRows = IndexSet(targetIndexes)
            // The window's, the same one Edit ▸ Undo uses.
            let undoManager = table.undoManager

            // A single song starts the list from there, like a double-click; several songs play only themselves.
            if targets.count == 1, let row = targetIndexes.first {
                menu.addItem(ActionMenuItem(String(localized: "Play")) { actions.play(row) })
            } else {
                menu.addItem(ActionMenuItem(String(localized: "Play")) { actions.playOnly(ids) })
            }
            menu.addItem(ActionMenuItem(String(localized: "Play Next")) { actions.playNext(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Add to Up Next")) { actions.enqueue(ids) })

            let addMenu = NSMenu()
            addMenu.addItem(ActionMenuItem(String(localized: "New Playlist")) { playlists.create(trackIDs: ids) })
            let editable = playlists.editable
            if !editable.isEmpty { addMenu.addItem(.separator()) }
            for list in editable {
                addMenu.addItem(ActionMenuItem(list.name) { playlists.add(ids, to: list.id, undoManager: undoManager) })
            }
            let addItem = NSMenuItem(title: String(localized: "Add to Playlist"), action: nil, keyEquivalent: "")
            addItem.submenu = addMenu
            menu.addItem(addItem)
            menu.addItem(.separator())

            let commonRating = Set(targets.map(\.rating)).count == 1 ? targets[0].rating : nil
            let ratingMenu = NSMenu()
            for value in stride(from: 5, through: 0, by: -1) {
                let item = ActionMenuItem(value == 0 ? String(localized: "None") : String(repeating: "★", count: value)) {
                    content.setRating(value, for: ids, undoManager: undoManager)
                }
                item.state = commonRating == value ? .on : .off
                ratingMenu.addItem(item)
            }
            let ratingItem = NSMenuItem(title: String(localized: "Rating"), action: nil, keyEquivalent: "")
            ratingItem.submenu = ratingMenu
            menu.addItem(ratingItem)

            let allStarred = targets.allSatisfy(\.isStarred)
            menu.addItem(ActionMenuItem(allStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")) {
                content.setStarred(!allStarred, for: ids, undoManager: undoManager)
            })
            if let downloads = parent.downloads {
                let allDownloaded = targets.allSatisfy { downloads.isDownloaded($0.id) }
                menu.addItem(ActionMenuItem(allDownloaded ? String(localized: "Remove Download") : String(localized: "Download")) {
                    if allDownloaded { downloads.remove(trackIDs: ids) } else { downloads.download(trackIDs: ids) }
                })
            }

            if targets.count == 1, let row = targets.first {
                menu.addItem(.separator())
                let album = ActionMenuItem(String(localized: "Show Album")) {
                    if let openPage, let albumID = row.albumID {
                        openPage(.album(albumID))
                    } else {
                        reveal(BrowserSelection(artistKey: row.albumArtistKey, albumID: row.albumID))
                    }
                }
                album.isEnabled = row.albumID != nil
                menu.addItem(album)
                menu.addItem(ActionMenuItem(String(localized: "Show Artist")) {
                    if let openPage {
                        openPage(.artist(row.albumArtistKey))
                    } else {
                        reveal(BrowserSelection(artistKey: row.albumArtistKey))
                    }
                })
            }

            menu.addItem(.separator())
            menu.addItem(ActionMenuItem(String(localized: "Get Info")) { LibraryTools.shared.showInfo(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Export as Playlist…")) { LibraryTools.shared.export(targets) })

            menu.addItem(.separator())
            if let playlist = parent.playlist, playlist.canEdit {
                menu.addItem(ActionMenuItem(String(localized: "Remove from Playlist")) { playlist.remove(targetRows) })
            }
            menu.addItem(ActionMenuItem(String(localized: "Copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Self.clipboardText(targets), forType: .string)
            })
        }
    }
}

// MARK: - Table and cells

final class TrackTableView: NSTableView {
    private var isTrimming = false

    /// Fits the columns into the visible area.
    func fitColumns() {
        sizeToFit()
        trimOverflow()
    }

    /// Distributing the width can leave half a point over, depending on the window width. That is enough for a
    /// horizontal scroller to appear although all columns fit. The widest column gives up the rest.
    func trimOverflow() {
        guard !isTrimming, let clip = enclosingScrollView?.contentView else { return }
        let overflow = frame.width - clip.bounds.width
        guard overflow > 0.01, overflow < 2 else { return }
        let roomy = tableColumns.filter { !$0.isHidden && $0.width - overflow >= $0.minWidth }
        guard let column = roomy.max(by: { $0.width < $1.width }) else { return }
        isTrimming = true
        column.width -= overflow
        isTrimming = false
    }

    var copyHandler: (() -> Void)?
    /// Return on a selected row.
    var playHandler: ((Int) -> Void)?
    var spaceHandler: (() -> Void)?
    /// Delete key and Edit > Delete.
    var deleteHandler: (() -> Void)?
    var canDelete: (() -> Bool)?

    /// View Options apply to the song list currently on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            ViewOptionsPresenter.shared.table = self
            ViewOptionsPresenter.shared.columnsRevision += 1
        }
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty {
            switch event.keyCode {
            case 36 where selectedRow >= 0, 76 where selectedRow >= 0:
                playHandler?(selectedRow)
                return
            case 49:
                // The space bar belongs to playback, not to type-to-select.
                spaceHandler?()
                return
            case 51 where canDelete?() == true, 117 where canDelete?() == true:
                deleteHandler?()
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }

    @objc func copy(_ sender: Any?) {
        copyHandler?()
    }

    @objc func delete(_ sender: Any?) {
        deleteHandler?()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) {
            return selectedRow >= 0
        }
        if item.action == #selector(delete(_:)) {
            return canDelete?() == true
        }
        return super.validateUserInterfaceItem(item)
    }

    /// Stars and heart respond to the first click, even in an unselected row.
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if responder is RatingControl || responder is FavoriteControl {
            return true
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }
}

/// Target of a menu item that runs a closure when chosen.
final class MenuAction: NSObject {
    /// Free-form tag, here the column in the table header menu.
    let key: String?
    private let handler: () -> Void

    init(key: String?, handler: @escaping () -> Void) {
        self.key = key
        self.handler = handler
    }

    @objc func run() {
        handler()
    }
}

/// Menu item that runs a closure when chosen.
func ActionMenuItem(_ title: String, key: String? = nil, handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(key: key, handler: handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
    item.target = action
    // `target` does not retain its target, `representedObject` does.
    item.representedObject = action
    return item
}

private final class TextCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("text")
    let label = NSTextField(labelWithString: "")
    /// Speaker in front of the song that is playing; otherwise zero width.
    private let icon = NSImageView()
    private let iconWidth: NSLayoutConstraint
    private let iconGap: NSLayoutConstraint

    init() {
        iconWidth = icon.widthAnchor.constraint(equalToConstant: 0)
        iconGap = label.leadingAnchor.constraint(equalTo: icon.trailingAnchor)
        super.init(frame: .zero)
        identifier = Self.identifier
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        icon.contentTintColor = Self.accent
        icon.isHidden = true
        addSubview(icon)
        addSubview(label)
        // As `textField`, the text follows the row's selection color by itself.
        textField = label
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWidth,
            iconGap,
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    /// Text color outside an emphasized selection; inside one it is always white.
    var textColor: NSColor = .labelColor {
        didSet { applyColors() }
    }

    /// - Parameter animated: The sound waves move while the song plays.
    func setIcon(_ symbol: String?, label description: String?, animated: Bool = false) {
        icon.removeAllSymbolEffects(animated: false)
        icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: description) }
        icon.isHidden = symbol == nil
        iconWidth.constant = symbol == nil ? 0 : 16
        iconGap.constant = symbol == nil ? 0 : 3
        if animated, symbol != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            icon.addSymbolEffect(.variableColor.iterative, options: .repeat(.continuous))
        }
    }

    private func applyColors() {
        let emphasized = backgroundStyle == .emphasized
        label.textColor = emphasized ? .alternateSelectedControlTextColor : textColor
        icon.contentTintColor = emphasized ? .alternateSelectedControlTextColor : Self.accent
    }

    private static let accent = NSColor(named: "AccentColor") ?? .controlAccentColor

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }
}

private final class RatingCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("rating")
    let control = RatingControl()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            control.centerYAnchor.constraint(equalTo: centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: RatingControl.starWidth * 5),
            control.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { control.isEmphasized = backgroundStyle == .emphasized }
    }
}

private final class FavoriteCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("favorite")
    let control = FavoriteControl()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            control.centerYAnchor.constraint(equalTo: centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: 20),
            control.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { control.isEmphasized = backgroundStyle == .emphasized }
    }
}

/// Draws an SF Symbol in one color, centered in the rectangle.
private func drawSymbol(_ name: String, pointSize: CGFloat, color: NSColor, in rect: NSRect) {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
    let size = image.size
    image.draw(in: NSRect(
        x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height
    ))
}

/// Five stars as in the iTunes song list: clicking or dragging rates, a click on the current rating
/// or dragging out to the left removes it.
final class RatingControl: NSControl {
    static let starWidth: CGFloat = 14

    var rating = 0 {
        didSet { if rating != oldValue { needsDisplay = true } }
    }
    var onChange: ((Int) -> Void)?
    var isEmphasized = false {
        didSet { if isEmphasized != oldValue { needsDisplay = true } }
    }

    private var isHovering = false {
        didSet { if isHovering != oldValue { needsDisplay = true } }
    }
    /// Rating under the pointer while the mouse button is down.
    private var pending: Int? {
        didSet { if pending != oldValue { needsDisplay = true } }
    }
    private var didDrag = false

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(String(localized: "Rating"))
        toolTip = String(localized: "Rate")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shown = pending ?? rating
        let color: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        for value in 1...5 {
            let rect = NSRect(x: CGFloat(value - 1) * Self.starWidth, y: 0, width: Self.starWidth, height: bounds.height)
            if value <= shown {
                drawSymbol("star.fill", pointSize: 10, color: color, in: rect)
            } else if isHovering || pending != nil {
                // Empty slots only appear under the pointer; otherwise the column would look busy.
                color.withAlphaComponent(0.35).setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.midX - 1.5, y: rect.midY - 1.5, width: 3, height: 3)).fill()
            }
        }
    }

    private func value(at event: NSEvent) -> Int {
        let x = convert(event.locationInWindow, from: nil).x
        return x < 0 ? 0 : min(5, Int(x / Self.starWidth) + 1)
    }

    override func mouseDown(with event: NSEvent) {
        didDrag = false
        pending = value(at: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let value = value(at: event)
        if value != pending {
            didDrag = true
            pending = value
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let value = pending else { return }
        pending = nil
        let new = !didDrag && value == rating ? 0 : value
        if new != rating {
            rating = new
            onChange?(new)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    // Cells are reused: the hover state belongs to the old row.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        isHovering = false
        pending = nil
    }

    // MARK: Accessibility

    override func accessibilityValue() -> Any? {
        rating == 0 ? String(localized: "None") : String(localized: "\(rating) of 5 stars")
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard rating < 5 else { return false }
        rating += 1
        onChange?(rating)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard rating > 0 else { return false }
        rating -= 1
        onChange?(rating)
        return true
    }
}

/// Heart that toggles the favorite. When empty it is only visible under the pointer.
final class FavoriteControl: NSControl {
    var isStarred = false {
        didSet { if isStarred != oldValue { needsDisplay = true } }
    }
    var onChange: ((Bool) -> Void)?
    var isEmphasized = false {
        didSet { if isEmphasized != oldValue { needsDisplay = true } }
    }
    private var isHovering = false {
        didSet { if isHovering != oldValue { needsDisplay = true } }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(String(localized: "Favorite"))
        toolTip = String(localized: "Favorite")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override func draw(_ dirtyRect: NSRect) {
        if isStarred {
            drawSymbol("heart.fill", pointSize: 10, color: isEmphasized ? .alternateSelectedControlTextColor : .systemPink, in: bounds)
        } else if isHovering {
            drawSymbol("heart", pointSize: 10, color: isEmphasized ? .alternateSelectedControlTextColor : .tertiaryLabelColor, in: bounds)
        }
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        toggle()
    }

    private func toggle() {
        isStarred.toggle()
        onChange?(isStarred)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        isHovering = false
    }

    override func accessibilityValue() -> Any? { isStarred ? 1 : 0 }

    override func accessibilityPerformPress() -> Bool {
        toggle()
        return true
    }
}

// MARK: - Album list

/// The songs of one album in the album list, in table rows including empty rows.
private struct AlbumGroup {
    var firstRow: Int
    var rowCount: Int
    var coverID: String?
}

/// Row of the album list: a line above an album's first song, and the selection starts only behind the cover.
private final class AlbumRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("albumRow")

    var startsGroup = false {
        didSet { if startsGroup != oldValue { needsDisplay = true } }
    }
    var isStriped = false {
        didSet { if isStriped != oldValue { needsDisplay = true } }
    }
    /// Thin line below the row.
    var showsLine = false {
        didSet { if showsLine != oldValue { needsDisplay = true } }
    }
    /// Right edge of the artwork column.
    var artworkEdge: CGFloat = 0 {
        didSet { if artworkEdge != oldValue { needsDisplay = true } }
    }

    /// Stripes and selection start behind the cover and end before the edge, as in the song list.
    private var contentRect: NSRect {
        let leading = max(artworkEdge, 10)
        return NSRect(x: leading, y: 0, width: max(0, bounds.width - leading - 10), height: bounds.height)
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isStriped {
            NSColor.alternatingContentBackgroundColors[1].setFill()
            NSBezierPath(roundedRect: contentRect, xRadius: 5, yRadius: 5).fill()
        }
        if showsLine {
            NSColor.gridColor.setFill()
            let content = contentRect
            NSRect(x: content.minX, y: isFlipped ? bounds.height - 1 : 0, width: content.width, height: 1).fill()
        }
        guard startsGroup else { return }
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = contentRect
        (isEmphasized ? NSColor.selectedContentBackgroundColor : NSColor.unemphasizedSelectedContentBackgroundColor).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        // Contiguous selection: no rounded corners inside, as in the song list.
        let half = rect.height / 2
        let upper = NSRect(x: rect.minX, y: isFlipped ? rect.minY : rect.midY, width: rect.width, height: half)
        let lower = NSRect(x: rect.minX, y: isFlipped ? rect.midY : rect.minY, width: rect.width, height: half)
        if isPreviousRowSelected { upper.fill() }
        if isNextRowSelected { lower.fill() }
    }
}

/// The covers of the album list. They float above the first column, one beside the rows of each visible album.
private final class ArtworkOverlay {
    private weak var table: NSTableView?
    private let covers: CoverArtCache
    private var groups: [AlbumGroup] = []
    /// Visible covers, by the index of their album.
    private var shown: [Int: ArtworkView] = [:]
    private var spare: [ArtworkView] = []

    init(table: NSTableView, covers: CoverArtCache) {
        self.table = table
        self.covers = covers
    }

    func reload(_ groups: [AlbumGroup]) {
        for view in shown.values { recycle(view) }
        shown.removeAll()
        self.groups = groups
        layout()
    }

    /// Puts the covers of the visible albums in place and clears away the rest.
    func layout() {
        guard let table else { return }
        var needed = Set<Int>()
        let column = table.column(withIdentifier: TrackTable.Artwork.column)
        let range = table.rows(in: table.visibleRect)
        if column >= 0, !groups.isEmpty, range.length > 0, !table.tableColumns[column].isHidden {
            let columnRect = table.rect(ofColumn: column)
            var index = groupIndex(containing: range.location)
            while index < groups.count, groups[index].firstRow < range.location + range.length {
                let group = groups[index]
                let top = table.rect(ofRow: group.firstRow)
                let bottom = table.rect(ofRow: group.firstRow + group.rowCount - 1)
                let side = max(0, min(
                    columnRect.width - 2 * TrackTable.Artwork.sidePadding,
                    bottom.maxY - top.minY - 2 * TrackTable.Artwork.topPadding
                ))
                let frame = NSRect(
                    x: columnRect.minX + (columnRect.width - side) / 2, y: top.minY + TrackTable.Artwork.topPadding,
                    width: side, height: side
                )
                let view = shown[index] ?? make(at: index, in: table)
                if view.frame != frame { view.frame = frame }
                view.show(group.coverID, covers: covers)
                needed.insert(index)
                index += 1
            }
        }
        for index in shown.keys where !needed.contains(index) {
            if let view = shown.removeValue(forKey: index) { recycle(view) }
        }
    }

    /// The album this table row belongs to.
    private func groupIndex(containing row: Int) -> Int {
        var low = 0
        var high = groups.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if groups[middle].firstRow <= row { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private func make(at index: Int, in table: NSTableView) -> ArtworkView {
        let view = spare.popLast() ?? ArtworkView()
        view.isHidden = false
        if view.superview !== table { table.addSubview(view) }
        shown[index] = view
        return view
    }

    private func recycle(_ view: ArtworkView) {
        view.clear()
        view.isHidden = true
        spare.append(view)
    }
}

private final class ArtworkView: NSView {
    private var task: Task<Void, Never>?
    private var coverID: String?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.borderWidth = 0.5
        // Above the table rows.
        layer?.zPosition = 1
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// Clicks go to the row underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ id: String?, covers: CoverArtCache) {
        guard id != coverID else { return }
        clear()
        coverID = id
        guard let id else { return }
        if let image = covers.cachedImage(id: id, size: .grid) {
            layer?.contents = image
            return
        }
        task = Task { [weak self] in
            let image = try? await covers.image(id: id, size: .grid)
            guard let self, !Task.isCancelled, self.coverID == id else { return }
            self.layer?.contents = image
        }
    }

    func clear() {
        task?.cancel()
        task = nil
        coverID = nil
        layer?.contents = nil
    }
}
#endif
