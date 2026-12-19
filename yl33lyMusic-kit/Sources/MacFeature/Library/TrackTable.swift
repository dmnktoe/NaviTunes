#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct TrackColumn {
    enum Kind {
        case text
        case number
        case rating
    }

    let field: TrackSortField
    let kind: Kind
    let width: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat
    var isHiddenByDefault = false

    static let numberingWidth: CGFloat = 48
    static let numberingMinimum: CGFloat = 40
    static let numberingMaximum: CGFloat = 80

    static let all: [TrackColumn] = [
        TrackColumn(field: .title, kind: .text, width: 260, minWidth: 120, maxWidth: 2000),
        TrackColumn(field: .duration, kind: .number, width: 56, minWidth: 48, maxWidth: 90),
        TrackColumn(field: .artist, kind: .text, width: 180, minWidth: 80, maxWidth: 2000),
        TrackColumn(field: .album, kind: .text, width: 200, minWidth: 80, maxWidth: 2000),
        TrackColumn(field: .genre, kind: .text, width: 100, minWidth: 50, maxWidth: 600),
        TrackColumn(field: .rating, kind: .rating, width: 82, minWidth: 82, maxWidth: 100),
        TrackColumn(field: .playCount, kind: .number, width: 84, minWidth: 40, maxWidth: 120),
        TrackColumn(field: .year, kind: .number, width: 48, minWidth: 40, maxWidth: 70, isHiddenByDefault: true),
        TrackColumn(field: .trackNumber, kind: .number, width: numberingWidth, minWidth: numberingMinimum, maxWidth: numberingMaximum, isHiddenByDefault: true),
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

struct NowPlayingMark: Equatable {
    var id: TrackRow.ID
    var isPlaying: Bool
}

struct TrackTable: NSViewRepresentable {
    struct Actions {
        var play: (_ row: Int) -> Void
        var playOnly: ([TrackRow.ID]) -> Void
        var playNext: ([TrackRow.ID]) -> Void
        var enqueue: ([TrackRow.ID]) -> Void
        var togglePlayPause: () -> Void
    }

    struct PlaylistEditing {
        var keys: [String]
        var numbers: [Int]
        var positionAscending: Binding<Bool>
        var canEdit: Bool
        var canReorder: Bool
        var move: (IndexSet, Int) -> Void
        var remove: (IndexSet) -> Void
    }

    struct AlbumDetail: Equatable {
        let missing: [ReleaseTrack]
        let placements: [TrackRow.ID: ReleaseTrack]
        let showsArtist: Bool
    }

    struct Artwork {
        let covers: CoverArtCache
        let albumTrackIDs: (String) -> [String]

        static let column = NSUserInterfaceItemIdentifier("artwork")
        static let sidePadding: CGFloat = 15
        static let topPadding: CGFloat = 9

        static func columnWidth(cover: CGFloat) -> CGFloat { cover + 2 * sidePadding }

        static func minimumRows(for appearance: TrackListAppearance) -> Int {
            let caption = appearance.coverSize >= AlbumCaptionMetrics.minimumCover
                ? AlbumCaptionMetrics(fontSize: appearance.fontSize).height : 0
            return Int(((appearance.coverSize + 2 * topPadding + caption) / appearance.rowHeight).rounded(.up))
        }

        static func needsReload(from old: TrackListAppearance, to new: TrackListAppearance) -> Bool {
            old.rowHeight != new.rowHeight || old.fontSize != new.fontSize || old.stripes != new.stripes
                || old.lines != new.lines || minimumRows(for: old) != minimumRows(for: new)
        }
        static let groupingFields: Set<TrackSortField> = [.album, .albumArtist, .artist, .year]
    }

    static let positionColumn = NSUserInterfaceItemIdentifier("position")
    static let trackNumberColumn = NSUserInterfaceItemIdentifier(TrackSortField.trackNumber.rawValue)
    static let heartColumn = NSUserInterfaceItemIdentifier("heart")
    static let heartWidth: CGFloat = 22

    let rows: [TrackRow]
    let generation: Int
    let layout: Int
    @Binding var selection: Set<String>
    @Binding var sort: TrackSort?
    let content: LibraryContent
    let playlists: PlaylistsModel
    let onReveal: (BrowserSelection) -> Void
    let onRate: (Int, TrackRow.ID) -> Void
    let onStar: (Bool, TrackRow.ID) -> Void
    let nowPlaying: NowPlayingMark?
    let actions: Actions
    var playlist: PlaylistEditing?
    var artwork: Artwork?
    var downloads: DownloadsModel?
    var albumDetail: AlbumDetail?
    var compactCovers: CoverArtCache?
    var compactColumnsRevision = 0

    var displaySettings = TrackDisplaySettings()

    @AppStorage(SettingsKey.albumListCoverSize) private var coverSize = CoverSizes.listStandard

    fileprivate var appearance: TrackListAppearance {
        var appearance = TrackListAppearance(
            density: displaySettings.density, textSize: displaySettings.textSize,
            stripes: displaySettings.stripes, lines: displaySettings.lines, coverSize: coverSize
        )
        if compactCovers != nil {
            appearance.rowHeight = max(appearance.rowHeight, CoverMetric.row + 2 * Spacing.xxs)
        }
        return appearance
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let table = TrackTableView()
        let isAlbumDetail = albumDetail != nil
        table.style = isAlbumDetail ? .plain : .inset
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = !isAlbumDetail
        table.allowsColumnResizing = !isAlbumDetail
        table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setAccessibilityLabel(String(localized: "Songs"))

        if let artwork {
            let column = NSTableColumn(identifier: Artwork.column)
            column.title = ""
            column.resizingMask = []
            table.addTableColumn(column)
            table.coverMenu = { [weak coordinator] point in
                guard let coordinator else { return nil }
                return coordinator.overlay?.menu(at: point, build: coordinator.albumMenu)
            }
            coordinator.overlay = ArtworkOverlay(table: table, covers: artwork.covers)
        }
        coordinator.apply(appearance, to: table)

        let heart = NSTableColumn(identifier: Self.heartColumn)
        heart.title = ""
        let heartSymbol = NSTextAttachment()
        heartSymbol.image = NSImage(systemSymbolName: "heart", accessibilityDescription: String(localized: "Favorite"))?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [.secondaryLabelColor]))
            )
        heart.headerCell.attributedStringValue = NSAttributedString(attachment: heartSymbol)
        heart.headerCell.alignment = .center
        heart.width = Self.heartWidth
        heart.minWidth = Self.heartWidth
        heart.maxWidth = Self.heartWidth
        heart.resizingMask = []
        heart.sortDescriptorPrototype = NSSortDescriptor(key: TrackSortField.favorite.rawValue, ascending: false)
        heart.headerToolTip = String(localized: "Favorite")
        table.addTableColumn(heart)
        if playlist != nil || albumDetail != nil {
            let column = NSTableColumn(identifier: Self.positionColumn)
            column.title = isAlbumDetail ? "#" : String(localized: "Pos.")
            column.headerCell.alignment = .right
            column.minWidth = isAlbumDetail ? 36 : TrackColumn.numberingMinimum
            column.maxWidth = isAlbumDetail ? 36 : TrackColumn.numberingMaximum
            column.width = isAlbumDetail ? 36 : TrackColumn.numberingWidth
            column.resizingMask = isAlbumDetail ? [] : .userResizingMask
            column.sortDescriptorPrototype = NSSortDescriptor(key: Self.positionColumn.rawValue, ascending: true)
            column.headerToolTip = albumDetail == nil
                ? String(localized: "Playlist Position — ascending restores playlist order")
                : String(localized: "Album Track Number")
            table.addTableColumn(column)
        }
        let specs = isAlbumDetail
            ? [TrackSortField.title, .artist, .rating, .duration].compactMap { field in
                TrackColumn.all.first { $0.field == field }
            }
            : TrackColumn.all
        for spec in specs {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(spec.field.rawValue))
            column.title = spec.field.title
            column.width = spec.width
            column.minWidth = spec.minWidth
            column.maxWidth = spec.maxWidth
            column.isHidden = albumDetail.map { spec.field == .artist && !$0.showsArtist } ?? spec.isHiddenByDefault
            if isAlbumDetail {
                column.resizingMask = spec.field == .title ? .autoresizingMask : []
                switch spec.field {
                case .title:
                    column.minWidth = 0
                    column.maxWidth = .greatestFiniteMagnitude
                case .artist:
                    column.width = 200
                case .rating:
                    column.title = ""
                case .duration:
                    column.width = 64
                default: break
                }
            }
            column.sortDescriptorPrototype = NSSortDescriptor(key: spec.field.rawValue, ascending: true)
            column.headerCell.alignment = spec.kind == .number ? .right : .left
            if spec.field == .trackNumber {
                column.title = "#"
                column.resizingMask = .userResizingMask
                column.headerToolTip = String(localized: "Album Track Number")
            }
            table.addTableColumn(column)
        }
        if albumDetail != nil {
            table.tableColumns.forEach { $0.sortDescriptorPrototype = nil }
        }
        if !isAlbumDetail {
            let autosave = artwork != nil ? "AlbumList" : playlist == nil ? "TrackList" : "PlaylistTracks"
            let name = displaySettings.section?.displayKey(autosave) ?? autosave
            table.autosaveName = name + (AppProfile.name.map { "." + $0 } ?? "")
            table.autosaveTableColumns = true
        }
        let leading = artwork != nil ? 1 : 0
        let pinned = [Self.heartColumn, Self.positionColumn, Self.trackNumberColumn].filter {
            table.column(withIdentifier: $0) >= 0
        }
        for (offset, identifier) in pinned.enumerated() {
            let index = table.column(withIdentifier: identifier)
            let destination = leading + offset
            if index >= 0, index != destination {
                table.moveColumn(index, toColumn: destination)
            }
        }
        coordinator.apply(appearance, to: table)

        table.dataSource = coordinator
        table.delegate = coordinator
        table.copyHandler = { [weak coordinator] in coordinator?.copySelection() }
        table.playHandler = { [weak coordinator] row in coordinator?.play(row: row) }
        table.spaceHandler = { [weak coordinator] in coordinator?.togglePlayPause() }
        table.deleteHandler = { [weak coordinator] in coordinator?.removeSelection() }
        table.canDelete = { [weak coordinator] in coordinator?.canRemove ?? false }
        table.setDraggingSourceOperationMask(playlist?.canReorder == true ? [.copy, .move] : .copy, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        if playlist?.canEdit == true {
            table.registerForDraggedTypes([TrackDrag.pasteboardType])
            table.draggingDestinationFeedbackStyle = .regular
        }
        table.hoverChanged = { [weak coordinator] old, new in coordinator?.hoverChanged(from: old, to: new) }
        table.target = coordinator
        table.doubleAction = #selector(Coordinator.rowDoubleClicked(_:))

        let menu = NSMenu()
        menu.delegate = coordinator
        table.menu = menu

        if !isAlbumDetail {
            let headerMenu = NSMenu()
            headerMenu.delegate = coordinator
            for group in TrackColumnGroup.allCases {
                if !headerMenu.items.isEmpty { headerMenu.addItem(.separator()) }
                headerMenu.addItem(.sectionHeader(title: group.title))
                if group == .music, playlist != nil {
                    let position = NSMenuItem(title: String(localized: "Position"), action: nil, keyEquivalent: "")
                    position.setMenuSymbol("list.number")
                    position.state = .on
                    position.isEnabled = false
                    headerMenu.addItem(position)
                }
                for field in group.fields {
                    let item = ActionMenuItem(field.title, systemImage: TrackColumnGroup.symbol(for: field), key: field.rawValue) { [weak table] in
                        guard let column = table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(field.rawValue)) else { return }
                        TrackColumnGroup.setVisible(column.isHidden, field: field, in: table)
                    }
                    headerMenu.addItem(item)
                }
            }
            table.headerView?.menu = headerMenu
            coordinator.headerMenu = headerMenu
        }
        coordinator.table = table

        let scroll = TrackScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = albumDetail == nil
        scroll.scrollsWithParent = isAlbumDetail
        scroll.autohidesScrollers = false
        scroll.borderType = .noBorder
        coordinator.observeLayout(of: scroll)
        return scroll
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let albumDetail, let width = proposal.width,
              let table = scroll.documentView as? NSTableView else { return nil }
        let count = rows.count + albumDetail.missing.count
        let height = CGFloat(count) * (appearance.rowHeight + table.intercellSpacing.height)
        return CGSize(width: width, height: ceil(height + (table.headerView?.frame.height ?? 0) + 2))
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.openPage = context.environment.openLibraryPage
        context.coordinator.table?.isCovered = !context.environment.isEnabled
        context.coordinator.update(self)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        private var parent: TrackTable
        private var rows: [TrackRow] = []
        private var missingByRow: [Int: ReleaseTrack] = [:]
        private var showsDiscNumber = false
        private var keys: [String]?
        private var numbers: [Int] = []
        private struct TrackReorder {
            let generation: Int
            let rows: IndexSet
        }

        private var trackReorder: TrackReorder?
        private var generation = -1
        private var layout = -1
        private var mark: NowPlayingMark?
        private var isUpdating = false
        private var hasFittedColumns = false
        weak var table: TrackTableView?
        weak var headerMenu: NSMenu?
        var openPage: OpenLibraryPageAction?

        private var display: [Int]?
        private var tableRows: [Int] = []
        private var groupStarts = Set<Int>()
        fileprivate var overlay: ArtworkOverlay?

        private var appearance = TrackListAppearance()
        private var playingFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        private var textFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        private var numberFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        private static let kinds = Dictionary(uniqueKeysWithValues: TrackColumn.all.map { ($0.field, $0.kind) })

        init(_ parent: TrackTable) {
            self.parent = parent
        }

        // MARK: - Syncing with SwiftUI

        func update(_ parent: TrackTable) {
            let albumChanged = self.parent.albumDetail != parent.albumDetail
            let compactModeChanged = (self.parent.compactCovers != nil) != (parent.compactCovers != nil)
            let compactColumnsChanged = self.parent.compactColumnsRevision != parent.compactColumnsRevision
            self.parent = parent
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }

            let appearanceChanged = appearance != parent.appearance
            let needsReload = compactModeChanged || (appearanceChanged && Artwork.needsReload(from: appearance, to: parent.appearance))
            let anchor = needsReload ? scrollAnchor(in: table) : nil
            if appearanceChanged { apply(parent.appearance, to: table) }
            table.setDraggingSourceOperationMask(parent.playlist?.canReorder == true ? [.copy, .move] : .copy, forLocal: true)
            if albumChanged, let detail = parent.albumDetail {
                table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.artist.rawValue))?.isHidden = !detail.showsArtist
                table.fitColumns()
            }

            let oldMark = mark
            mark = parent.nowPlaying
            if generation == parent.generation, !appearanceChanged, oldMark != mark {
                reloadTitles(of: [oldMark?.id, mark?.id])
            }

            if generation != parent.generation || needsReload || albumChanged {
                if generation == -1, parent.albumDetail == nil {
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
            } else {
                if appearanceChanged { refreshArtworkEdge(in: table) }
                if selectedIDs(in: table) != parent.selection {
                    select(parent.selection, in: table, scroll: false)
                }
            }

            if compactColumnsChanged, parent.compactCovers != nil {
                reloadTitles(of: rows.map(\.id))
            }

            let descriptor = parent.sort.map { NSSortDescriptor(key: $0.field.rawValue, ascending: $0.order == .forward) }
                ?? parent.playlist.map {
                    NSSortDescriptor(key: TrackTable.positionColumn.rawValue, ascending: $0.positionAscending.wrappedValue)
                }
            let descriptors = descriptor.map { [$0] } ?? []
            if parent.albumDetail == nil, table.sortDescriptors != descriptors {
                table.sortDescriptors = descriptors
            }
        }

        func apply(_ new: TrackListAppearance, to table: NSTableView) {
            appearance = new
            textFont = NSFont.systemFont(ofSize: new.fontSize)
            numberFont = NSFont.monospacedDigitSystemFont(ofSize: new.fontSize, weight: .regular)
            playingFont = NSFont.systemFont(ofSize: new.fontSize, weight: .semibold)
            table.rowHeight = new.rowHeight
            overlay?.metrics = AlbumCaptionMetrics(fontSize: new.fontSize)
            overlay?.coverSize = new.coverSize
            if parent.albumDetail != nil {
                table.usesAlternatingRowBackgroundColors = false
                table.gridStyleMask = .solidHorizontalGridLineMask
            } else if parent.artwork == nil {
                table.usesAlternatingRowBackgroundColors = new.stripes
                table.gridStyleMask = new.lines ? .solidHorizontalGridLineMask : []
            } else if let column = table.tableColumn(withIdentifier: Artwork.column) {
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

        private func refreshArtworkEdge(in table: NSTableView) {
            let column = table.column(withIdentifier: Artwork.column)
            let edge = display != nil && column >= 0 ? table.rect(ofColumn: column).maxX : 0
            table.enumerateAvailableRowViews { view, _ in
                (view as? AlbumRowView)?.artworkEdge = edge
            }
            overlay?.layout()
        }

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

        private func reloadTitles(of ids: [String?]) {
            guard let table else { return }
            let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.title.rawValue))
            guard column >= 0 else { return }
            let changed = Set(ids.compactMap { $0 })
            guard !changed.isEmpty else { return }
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

        private func rebuildAlbumRows(_ detail: AlbumDetail) {
            var order = rows.indices.map { index in
                let track = rows[index]
                let placement = detail.placements[track.id]
                return (
                    disc: placement?.disc ?? max(1, track.discNumber),
                    position: placement?.position ?? track.trackNumber,
                    index: index,
                    missing: nil as ReleaseTrack?
                )
            }
            order += detail.missing.map { ($0.disc, $0.position, -1, $0) }
            order.sort { ($0.disc, $0.position, $0.index) < ($1.disc, $1.position, $1.index) }
            showsDiscNumber = Set(order.map(\.disc)).count > 1
            display = order.map(\.index)
            tableRows = Array(repeating: 0, count: rows.count)
            missingByRow = [:]
            for (row, entry) in order.enumerated() {
                if let missing = entry.missing {
                    missingByRow[row] = missing
                } else {
                    tableRows[entry.index] = row
                }
            }
        }

        private func albumNumber(disc: Int, number: String) -> String {
            showsDiscNumber ? "\(disc).\(number)" : number
        }

        private func rebuildGroups() -> [AlbumGroup] {
            if let detail = parent.albumDetail {
                rebuildAlbumRows(detail)
                return []
            }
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
            let minimumRows = Artwork.minimumRows(for: appearance)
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
                let lead = rows[start]
                groups.append(AlbumGroup(
                    firstRow: first, rowCount: display.count - first, coverID: lead.coverArt,
                    title: lead.album.isEmpty ? String(localized: "Unknown Album") : lead.album,
                    artist: lead.albumArtist.isEmpty ? lead.artist : lead.albumArtist,
                    details: [lead.genre, lead.year > 0 ? String(lead.year) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                ))
                start = end
            }
            self.display = display
            self.tableRows = tableRows
            groupStarts = Set(groups.map(\.firstRow))
            return groups
        }

        @objc private func trimColumns() {
            guard let table else { return }
            if !hasFittedColumns, let clip = table.enclosingScrollView?.contentView, clip.bounds.width > 0 {
                hasFittedColumns = true
                table.fitColumns()
                clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY))
                table.enclosingScrollView?.reflectScrolledClipView(clip)
                return
            }
            table.trimOverflow()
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

        func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
            let heart = tableView.column(withIdentifier: TrackTable.heartColumn)
            if heart >= 0 {
                let lastPinned = max(
                    heart,
                    tableView.column(withIdentifier: TrackTable.positionColumn),
                    tableView.column(withIdentifier: TrackTable.trackNumberColumn)
                )
                return columnIndex > lastPinned && (newColumnIndex == -1 || newColumnIndex > lastPinned)
            }
            guard parent.artwork != nil else { return true }
            return columnIndex != 0 && newColumnIndex != 0
        }

        func hoverChanged(from old: Int, to new: Int) {
            guard let table else { return }
            let column = table.column(withIdentifier: TrackTable.heartColumn)
            guard column >= 0 else { return }
            for row in [old, new] where row >= 0 && row < table.numberOfRows {
                (table.view(atColumn: column, row: row, makeIfNecessary: false) as? FavoriteCell)?.control.isRowHovered = row == new
            }
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            missingByRow[row] == nil
        }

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

        private func key(_ index: Int) -> String {
            keys?[index] ?? rows[index].id
        }

        private func selectedIDs(in table: NSTableView) -> Set<String> {
            Set(tracks(in: table.selectedRowIndexes).map { key($0) })
        }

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
                var rect = table.rect(ofRow: indexes.first ?? 0)
                rect.origin.x = table.visibleRect.minX
                rect.size.width = 1
                table.scrollToVisible(rect)
            }
            if indexes.count != ids.count {
                let visible = Set(tracks(in: indexes).map { key($0) })
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.selection == ids else { return }
                    self.parent.selection = visible
                }
            }
        }

        // MARK: - Rows

        private func compactSubtitle(in table: NSTableView) -> TrackLabelStyle.Subtitle {
            let artistVisible = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.artist.rawValue))?.isHidden == false
            let albumVisible = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.album.rawValue))?.isHidden == false
            switch (artistVisible, albumVisible) {
            case (true, true): return .none
            case (true, false): return .album
            case (false, true): return .artist
            case (false, false): return .artistAndAlbum
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, tableColumn.identifier != Artwork.column else { return nil }
            if let missing = missingByRow[row] {
                let identifier = tableColumn.identifier.rawValue
                let field = TrackSortField(rawValue: identifier)
                let isNumber = tableColumn.identifier == TrackTable.positionColumn || field == .duration
                let title: String
                switch field {
                case .title:
                    title = String(localized: "\(missing.title) — Not in Your Library")
                case .duration:
                    guard let duration = missing.duration else { return nil }
                    title = Formats.trackTime(seconds: duration)
                default:
                    guard tableColumn.identifier == TrackTable.positionColumn else { return nil }
                    title = albumNumber(disc: missing.disc, number: missing.number)
                }
                let cell = tableView.makeView(withIdentifier: TextCell.identifier, owner: nil) as? TextCell ?? TextCell()
                cell.label.stringValue = title
                cell.label.alignment = isNumber ? .right : .left
                cell.label.font = isNumber ? numberFont : textFont
                cell.textColor = .secondaryLabelColor
                cell.setIcon(nil, label: nil)
                return cell
            }
            guard let index = track(at: row) else { return nil }
            if tableColumn.identifier == TrackTable.heartColumn {
                let item = rows[index]
                let cell = tableView.makeView(withIdentifier: FavoriteCell.identifier, owner: nil) as? FavoriteCell ?? FavoriteCell()
                cell.control.isStarred = item.isStarred
                cell.control.isRowHovered = row == (tableView as? TrackTableView)?.hoveredRow
                cell.control.onChange = { [weak self] starred in self?.parent.onStar(starred, item.id) }
                return cell
            }
            if tableColumn.identifier == TrackTable.positionColumn {
                let cell = tableView.makeView(withIdentifier: TextCell.identifier, owner: nil) as? TextCell ?? TextCell()
                if let detail = parent.albumDetail {
                    let track = rows[index]
                    let placement = detail.placements[track.id]
                    let disc = placement?.disc ?? max(1, track.discNumber)
                    let number = placement?.number ?? (track.trackNumber > 0 ? String(track.trackNumber) : "–")
                    cell.label.stringValue = albumNumber(disc: disc, number: number)
                } else {
                    cell.label.stringValue = index < numbers.count ? String(numbers[index]) : ""
                }
                cell.label.alignment = .right
                cell.label.font = numberFont
                cell.textColor = .secondaryLabelColor
                cell.setIcon(nil, label: nil)
                return cell
            }
            guard let field = TrackSortField(rawValue: tableColumn.identifier.rawValue) else { return nil }
            let item = rows[index]
            if field == .title, let covers = parent.compactCovers {
                let cell = tableView.makeView(withIdentifier: CompactTrackCell.identifier, owner: nil) as? CompactTrackCell
                    ?? CompactTrackCell()
                cell.configure(
                    track: item, covers: covers, isCurrent: mark?.id == item.id,
                    subtitle: compactSubtitle(in: tableView),
                    openArtist: { [weak self] in self?.showArtist($0) },
                    openAlbum: { [weak self] _ in self?.showAlbum(item) }
                )
                return cell
            }
            switch Self.kinds[field] ?? .text {
            case .rating:
                let cell = tableView.makeView(withIdentifier: RatingCell.identifier, owner: nil) as? RatingCell ?? RatingCell()
                cell.control.rating = item.rating
                cell.control.onChange = { [weak self] rating in self?.parent.onRate(rating, item.id) }
                return cell
            case .text where field == .artist:
                let cell = tableView.makeView(withIdentifier: LinksCell.identifier, owner: nil) as? LinksCell ?? LinksCell()
                let showsCredit = parent.albumDetail == nil || item.hasGuestArtists
                let credits = showsCredit ? item.linkedArtists.filter { !$0.name.isEmpty } : []
                cell.field.font = textFont
                cell.field.fallback = showsCredit ? item.artist : ""
                cell.field.links = credits.map(\.name)
                cell.field.onOpen = { [weak self] index in self?.showArtist(credits[index].key) }
                return cell
            case .text where field == .album:
                let cell = tableView.makeView(withIdentifier: LinksCell.identifier, owner: nil) as? LinksCell ?? LinksCell()
                cell.field.font = textFont
                cell.field.fallback = item.album
                cell.field.links = item.albumID == nil || item.album.isEmpty ? [] : [item.album]
                cell.field.onOpen = { [weak self] _ in self?.showAlbum(item) }
                return cell
            case .text, .number:
                let cell = tableView.makeView(withIdentifier: TextCell.identifier, owner: nil) as? TextCell ?? TextCell()
                let isNumber = Self.kinds[field] == .number
                cell.label.stringValue = TrackColumn.text(field, item)
                cell.label.alignment = isNumber ? .right : .left
                if field == .title, let mark, mark.id == item.id {
                    cell.label.font = playingFont
                    cell.textColor = Palette.accentNSColor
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

        private func showAlbum(_ row: TrackRow) {
            if let openPage, let albumID = row.albumID {
                openPage(.album(albumID))
            } else {
                parent.onReveal(BrowserSelection(artistKey: row.albumArtistKey, albumID: row.albumID))
            }
        }

        private func showArtist(_ key: String) {
            if let openPage {
                openPage(.artist(key))
            } else {
                parent.onReveal(BrowserSelection(artistKey: key))
            }
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            guard let index = track(at: row) else { return nil }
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
                parent.playlist?.positionAscending.wrappedValue = descriptor.ascending
                parent.sort = nil
            } else if let field = descriptor.key.flatMap(TrackSortField.init) {
                parent.playlist?.positionAscending.wrappedValue = true
                parent.sort = TrackSort(field, order: descriptor.ascending ? .forward : .reverse)
            }
        }

        // MARK: - Dragging and removing

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard let index = track(at: row),
                  let data = TrackSelection(trackIDs: [rows[index].id]).pasteboardData else { return nil }
            let item = NSPasteboardItem()
            item.setData(data, forType: TrackDrag.pasteboardType)
            return item
        }

        func tableView(
            _ tableView: NSTableView, draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
        ) {
            guard parent.playlist?.canReorder == true else { return }
            trackReorder = TrackReorder(generation: generation, rows: IndexSet(tracks(in: rowIndexes)))
        }

        func tableView(
            _ tableView: NSTableView, draggingSession session: NSDraggingSession,
            endedAt screenPoint: NSPoint, operation: NSDragOperation
        ) {
            trackReorder = nil
        }

        func tableView(
            _ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
            proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard let reorder = validReorder(info, in: tableView) else { return [] }
            var destination = min(max(row, 0), rows.count)
            if dropOperation == .on, rows.indices.contains(row) {
                let point = tableView.convert(info.draggingLocation, from: nil)
                if point.y > tableView.rect(ofRow: row).midY { destination += 1 }
            }
            tableView.setDropRow(destination, dropOperation: .above)
            info.numberOfValidItemsForDrop = reorder.rows.count
            return .move
        }

        func tableView(
            _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
            row: Int, dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard dropOperation == .above, let playlist = parent.playlist,
                  let reorder = validReorder(info, in: tableView) else { return false }
            trackReorder = nil
            playlist.move(reorder.rows, min(max(row, 0), rows.count))
            return true
        }

        private func validReorder(_ info: any NSDraggingInfo, in tableView: NSTableView) -> TrackReorder? {
            guard parent.playlist?.canReorder == true, let trackReorder, !trackReorder.rows.isEmpty,
                  trackReorder.generation == generation, (info.draggingSource as? NSTableView) === tableView,
                  info.draggingSourceOperationMask.contains(.move) else { return nil }
            return trackReorder
        }

        var canRemove: Bool {
            guard let table, let playlist = parent.playlist else { return false }
            return playlist.canEdit && !table.selectedRowIndexes.isEmpty
        }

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

        fileprivate func albumMenu(for group: AlbumGroup) -> NSMenu? {
            guard let first = track(at: group.firstRow), let artwork = parent.artwork else { return nil }
            let row = rows[first]
            let ids = row.albumID.map(artwork.albumTrackIDs) ?? tracks(
                in: IndexSet(integersIn: group.firstRow..<(group.firstRow + group.rowCount))
            ).map { rows[$0].id }
            guard !ids.isEmpty else { return nil }
            let actions = parent.actions
            let menu = NSMenu(title: group.title)
            menu.addItem(ActionMenuItem(String(localized: "Play Album"), systemImage: TrackMenuIcon.play) { actions.playOnly(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Play Next"), systemImage: TrackMenuIcon.playNext) { actions.playNext(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Add to Up Next"), systemImage: TrackMenuIcon.enqueue) { actions.enqueue(ids) })
            menu.addItem(.separator())
            if row.albumID != nil {
                menu.addItem(ActionMenuItem(String(localized: "Show Album"), systemImage: TrackMenuIcon.album) { [weak self] in
                    self?.showAlbum(row)
                })
            }
            menu.addItem(ActionMenuItem(String(localized: "Show Artist"), systemImage: TrackMenuIcon.artist) { [weak self] in
                self?.showArtist(row.albumArtistKey)
            })
            return menu
        }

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
            var indexes = table.selectedRowIndexes
            let clicked = table.albumMenuRow ?? table.clickedRow
            guard missingByRow[clicked] == nil else { return }
            if clicked >= 0, !indexes.contains(clicked) {
                indexes = IndexSet(integer: clicked)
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
            let undoManager = table.undoManager

            if targets.count == 1, let row = targetIndexes.first {
                menu.addItem(ActionMenuItem(String(localized: "Play"), systemImage: TrackMenuIcon.play) { actions.play(row) })
            } else {
                menu.addItem(ActionMenuItem(String(localized: "Play"), systemImage: TrackMenuIcon.play) { actions.playOnly(ids) })
            }
            menu.addItem(ActionMenuItem(String(localized: "Play Next"), systemImage: TrackMenuIcon.playNext) { actions.playNext(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Add to Up Next"), systemImage: TrackMenuIcon.enqueue) { actions.enqueue(ids) })

            let addMenu = NSMenu()
            addMenu.addItem(ActionMenuItem(String(localized: "New Playlist"), systemImage: TrackMenuIcon.newPlaylist) { playlists.create(trackIDs: ids) })
            let editable = playlists.editable
            if !editable.isEmpty { addMenu.addItem(.separator()) }
            for list in editable {
                addMenu.addItem(ActionMenuItem(list.name) { playlists.add(ids, to: list.id, undoManager: undoManager) })
            }
            let addItem = NSMenuItem(title: String(localized: "Add to Playlist"), action: nil, keyEquivalent: "")
            addItem.setMenuSymbol(TrackMenuIcon.playlist)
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
            ratingItem.setMenuSymbol(TrackMenuIcon.rating)
            ratingItem.submenu = ratingMenu
            menu.addItem(ratingItem)

            let allStarred = targets.allSatisfy(\.isStarred)
            menu.addItem(ActionMenuItem(
                allStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                systemImage: allStarred ? TrackMenuIcon.unfavorite : TrackMenuIcon.favorite
            ) {
                content.setStarred(!allStarred, for: ids, undoManager: undoManager)
            })
            if let downloads = parent.downloads {
                let allDownloaded = targets.allSatisfy { downloads.isDownloaded($0.id) }
                menu.addItem(ActionMenuItem(
                    allDownloaded ? String(localized: "Remove Download") : String(localized: "Download"),
                    systemImage: allDownloaded ? TrackMenuIcon.removeDownload : TrackMenuIcon.download
                ) {
                    if allDownloaded { downloads.remove(trackIDs: ids) } else { downloads.download(trackIDs: ids) }
                })
            }

            if targets.count == 1, let row = targets.first {
                menu.addItem(.separator())
                let album = ActionMenuItem(String(localized: "Show Album"), systemImage: TrackMenuIcon.album) {
                    if let openPage, let albumID = row.albumID {
                        openPage(.album(albumID))
                    } else {
                        reveal(BrowserSelection(artistKey: row.albumArtistKey, albumID: row.albumID))
                    }
                }
                album.isEnabled = row.albumID != nil
                menu.addItem(album)
                let showArtist: (String) -> Void = { key in
                    if let openPage {
                        openPage(.artist(key))
                    } else {
                        reveal(BrowserSelection(artistKey: key))
                    }
                }
                let artists = row.linkedArtists
                if artists.count == 1, let artist = artists.first {
                    menu.addItem(ActionMenuItem(String(localized: "Show Artist"), systemImage: TrackMenuIcon.artist) { showArtist(artist.key) })
                } else {
                    let artistMenu = NSMenu()
                    for artist in artists {
                        artistMenu.addItem(ActionMenuItem(artist.name) { showArtist(artist.key) })
                    }
                    let artistItem = NSMenuItem(title: String(localized: "Show Artist"), action: nil, keyEquivalent: "")
                    artistItem.setMenuSymbol(TrackMenuIcon.artist)
                    artistItem.submenu = artistMenu
                    menu.addItem(artistItem)
                }
            }

            menu.addItem(.separator())
            menu.addItem(ActionMenuItem(String(localized: "Get Info"), systemImage: TrackMenuIcon.info) { LibraryTools.shared.showInfo(ids) })
            menu.addItem(ActionMenuItem(String(localized: "Export as Playlist…"), systemImage: TrackMenuIcon.export) { LibraryTools.shared.export(targets) })

            menu.addItem(.separator())
            if let playlist = parent.playlist, playlist.canEdit {
                menu.addItem(ActionMenuItem(String(localized: "Remove from Playlist"), systemImage: "minus.circle") { playlist.remove(targetRows) })
            }
            menu.addItem(ActionMenuItem(String(localized: "Copy"), systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Self.clipboardText(targets), forType: .string)
            })
        }
    }
}
#endif

