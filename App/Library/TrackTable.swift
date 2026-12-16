import AppKit
import LibraryStore
import NaviTunesUI
import SwiftUI

// Die Tabelle der Titelliste ist eine AppKit-Tabelle (NSTableView) in einer SwiftUI-Hülle.
// Gemessen mit 50.000 Titeln: Die SwiftUI-Tabelle blockiert die Oberfläche beim Umsortieren
// 1 bis 2,5 Sekunden, weil sie alte und neue Zeilen vergleicht. NSTableView fragt nur die
// sichtbaren Zeilen ab und bleibt bei jeder Größe sofort bedienbar.

/// Eine Spalte der Titelliste.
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
        case .bitRate: row.bitRate > 0 ? "\(row.bitRate) kbit/s" : ""
        case .format: row.suffix.uppercased()
        case .size: Formats.size(bytes: row.size)
        case .rating, .favorite: ""
        }
    }
}

/// Der laufende Titel, für das Lautsprecher-Symbol in der Liste.
struct NowPlayingMark: Equatable {
    var id: TrackRow.ID
    var isPlaying: Bool
}

struct TrackTable: NSViewRepresentable {
    /// Was die Liste abspielen kann.
    struct Actions {
        /// Doppelklick oder Eingabetaste: die Liste ab dieser Zeile.
        var play: (_ row: Int) -> Void
        /// Nur diese Titel.
        var playOnly: ([TrackRow.ID]) -> Void
        var playNext: ([TrackRow.ID]) -> Void
        var enqueue: ([TrackRow.ID]) -> Void
        /// Leertaste.
        var togglePlayPause: () -> Void
    }

    /// Was die Tabelle zusätzlich kann, wenn sie eine Wiedergabeliste zeigt.
    struct PlaylistEditing {
        /// Eindeutiger Schlüssel je Zeile: Derselbe Titel kann in einer Liste mehrfach vorkommen.
        var keys: [String]
        /// Nummer in der Liste, je Zeile.
        var numbers: [Int]
        /// Intelligente und fremde Listen lassen sich nicht ändern.
        var canEdit: Bool
        /// Umsortieren geht nur in der Reihenfolge der Liste und ohne Suche.
        var canReorder: Bool
        /// Zeilen vor die Zielzeile ziehen (Zielzeile = Zeilenzahl: ans Ende).
        var move: (IndexSet, Int) -> Void
        var remove: (IndexSet) -> Void
    }

    /// Albumliste wie in iTunes 9: links neben den Titeln eines Albums steht dessen Cover.
    struct Artwork {
        let covers: CoverArtCache

        static let column = NSUserInterfaceItemIdentifier("artwork")
        /// Luft um das Cover: seitlich und oben wie unten.
        static let sidePadding: CGFloat = 15
        static let topPadding: CGFloat = 9

        static func columnWidth(cover: CGFloat) -> CGFloat { cover + 2 * sidePadding }

        /// Kürzere Alben bekommen Leerzeilen, damit das Cover Platz hat.
        static func minimumRows(cover: CGFloat, rowHeight: CGFloat) -> Int {
            Int(((cover + 2 * topPadding) / rowHeight).rounded(.up))
        }
        /// Nur bei diesen Sortierungen stehen die Titel eines Albums beisammen.
        static let groupingFields: Set<TrackSortField> = [.album, .albumArtist, .artist, .year]
    }

    static let positionColumn = NSUserInterfaceItemIdentifier("position")

    let rows: [TrackRow]
    /// Ändert sich mit jeder Änderung an `rows`; erspart den Vergleich der Listen.
    let generation: Int
    /// Ändert sich, wenn Filter oder Sortierung gewechselt haben: Dann springt die Liste zur Auswahl oder nach oben.
    let layout: Int
    /// Schlüssel der ausgewählten Zeilen: die IDs der Titel, in Wiedergabelisten `PlaylistEditing.keys`.
    @Binding var selection: Set<String>
    /// `nil` ist die Reihenfolge der Wiedergabeliste.
    @Binding var sort: TrackSort?
    let content: LibraryContent
    let playlists: PlaylistsModel
    let onReveal: (BrowserSelection) -> Void
    /// Klick auf die Sterne einer Zeile: neue Bewertung und die ID der Zeile.
    let onRate: (Int, TrackRow.ID) -> Void
    let onStar: (Bool, TrackRow.ID) -> Void
    let nowPlaying: NowPlayingMark?
    let actions: Actions
    var playlist: PlaylistEditing?
    var artwork: Artwork?

    // Darstellungsoptionen, für alle Titellisten gemeinsam.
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
        table.setAccessibilityLabel("Titel")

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
            column.headerToolTip = "Reihenfolge der Wiedergabeliste"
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
        // Breite, Reihenfolge und Sichtbarkeit der Spalten merkt sich die Tabelle selbst, je Profil getrennt.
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
        // Titel lassen sich auf eine Wiedergabeliste in der Seitenleiste ziehen, in einer Liste auch umsortieren.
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
        context.coordinator.update(self)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        private var parent: TrackTable
        private var rows: [TrackRow] = []
        private var keys: [String]?
        private var numbers: [Int] = []
        /// Zeilen, die gerade aus dieser Tabelle gezogen werden.
        private var draggedRows = IndexSet()
        private var generation = -1
        private var layout = -1
        private var mark: NowPlayingMark?
        /// Die Tabelle wird gerade von hier aus geändert; ihre Rückmeldungen sind dann kein Wunsch des Nutzers.
        private var isUpdating = false
        weak var table: TrackTableView?
        weak var headerMenu: NSMenu?

        /// Albumliste: je Tabellenzeile der Index des Titels in `rows`, `-1` für eine Leerzeile. `nil` ohne Gruppen.
        private var display: [Int]?
        /// Albumliste: je Titel seine Tabellenzeile.
        private var tableRows: [Int] = []
        private var groupStarts = Set<Int>()
        fileprivate var overlay: ArtworkOverlay?

        /// Die Darstellungsoptionen, wie sie die Tabelle gerade zeigt.
        private var appearance = TrackListAppearance()
        private var playingFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        private var textFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        private var numberFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        private static let accent = NSColor(named: "AccentColor") ?? .controlAccentColor
        private static let kinds = Dictionary(uniqueKeysWithValues: TrackColumn.all.map { ($0.field, $0.kind) })

        init(_ parent: TrackTable) {
            self.parent = parent
        }

        // MARK: - Abgleich mit SwiftUI

        func update(_ parent: TrackTable) {
            self.parent = parent
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }

            // Neue Darstellungsoptionen: Der oberste sichtbare Titel bleibt dabei an seinem Platz.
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
                    // Gemerkte Spaltenbreiten stammen oft aus einem anders breiten Fenster: einmal einpassen,
                    // sobald die Tabelle ihre Größe hat. Danach hält sie die Spalten selbst passend.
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

        /// Stellt Zeilenhöhe, Schrift, Streifen, Linien und die Breite der Cover-Spalte ein.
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
                // In der Albumliste zeichnen die Zeilen Streifen und Linien selbst, erst hinter dem Cover.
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

        /// Der oberste sichtbare Titel und sein Abstand zum oberen Rand.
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

        /// Zeichnet die Titelzelle dieser Titel neu, wenn sich das Lautsprecher-Symbol ändert.
        private func reloadTitles(of ids: [String?]) {
            guard let table else { return }
            let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier(TrackSortField.title.rawValue))
            guard column >= 0 else { return }
            let changed = Set(ids.compactMap { $0 })
            guard !changed.isEmpty else { return }
            // In einer Wiedergabeliste kann der Titel mehrfach stehen.
            var indexes = IndexSet()
            for (index, row) in rows.enumerated() where changed.contains(row.id) {
                indexes.insert(tableRow(ofTrack: index))
            }
            if !indexes.isEmpty {
                table.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: column))
            }
        }

        // MARK: - Albumliste

        private var rowCount: Int { display?.count ?? rows.count }

        /// Der Titel in dieser Tabellenzeile; `nil` für Leerzeilen der Albumliste.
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

        /// Fasst aufeinanderfolgende Titel desselben Albums zusammen und füllt kurze Alben mit Leerzeilen auf.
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

        /// Ändert sich die Breite des Ausschnitts oder der Tabelle, etwa weil die senkrechte Bildlaufleiste
        /// dazukommt, nimmt die Tabelle einen Rest-Überstand wieder heraus.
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

        /// Die Cover-Spalte bleibt vorn.
        func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
            guard parent.artwork != nil else { return true }
            return columnIndex != 0 && newColumnIndex != 0
        }

        /// Leerzeilen lassen sich nicht auswählen; die Pfeiltasten springen über sie hinweg.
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

        // MARK: - Abspielen

        /// - Parameter row: Zeile der Tabelle.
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

        /// Der Schlüssel eines Titels (Index in `rows`) für die Auswahl.
        private func key(_ index: Int) -> String {
            keys?[index] ?? rows[index].id
        }

        private func selectedIDs(in table: NSTableView) -> Set<String> {
            Set(tracks(in: table.selectedRowIndexes).map { key($0) })
        }

        /// Überträgt die Auswahl (IDs) auf die Zeilen der Tabelle. Was nicht mehr in der Liste steht, fällt aus der Auswahl.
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
                // Nicht mitten in der Aktualisierung der Ansicht.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.selection == ids else { return }
                    self.parent.selection = visible
                }
            }
        }

        // MARK: - Zeilen

        func numberOfRows(in tableView: NSTableView) -> Int { rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            // Leerzeilen und die Cover-Spalte bleiben leer; die Cover schweben darüber.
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
                // Der Titel führt, die übrigen Spalten treten zurück; der laufende Titel trägt die App-Farbe.
                if field == .title, let mark, mark.id == item.id {
                    cell.label.font = playingFont
                    cell.textColor = Self.accent
                    cell.setIcon(
                        mark.isPlaying ? "speaker.wave.2.fill" : "speaker.fill", label: mark.isPlaying ? "Läuft gerade" : "Angehalten",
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
            // Tippen springt in der sortierten Spalte, wenn sie Text enthält, sonst zum Titel.
            switch parent.sort?.field {
            case .artist: return rows[index].artist
            case .album: return rows[index].album
            case .albumArtist: return rows[index].albumArtist
            case .genre: return rows[index].genre
            default: return rows[index].title
            }
        }

        // MARK: - Rückmeldungen der Tabelle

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

        // MARK: - Ziehen und Entfernen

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
            // Das Ziel hat die Titel beim Ablegen schon gelesen.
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

        /// Entf-Taste und „Bearbeiten > Löschen“: nimmt die Auswahl aus der Wiedergabeliste.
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

        // MARK: - Menüs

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
            // Rechtsklick auf eine nicht ausgewählte Zeile meint nur diese, sonst die ganze Auswahl.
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
            let actions = parent.actions
            let playlists = parent.playlists
            let targetRows = IndexSet(targetIndexes)

            // Ein einzelner Titel startet die Liste ab dort, wie ein Doppelklick; mehrere spielen nur sich selbst.
            if targets.count == 1, let row = targetIndexes.first {
                menu.addItem(ActionMenuItem("Wiedergeben") { actions.play(row) })
            } else {
                menu.addItem(ActionMenuItem("Wiedergeben") { actions.playOnly(ids) })
            }
            menu.addItem(ActionMenuItem("Als Nächstes spielen") { actions.playNext(ids) })
            menu.addItem(ActionMenuItem("Zur Warteschlange hinzufügen") { actions.enqueue(ids) })

            let addMenu = NSMenu()
            addMenu.addItem(ActionMenuItem("Neue Wiedergabeliste") { playlists.create(trackIDs: ids) })
            let editable = playlists.editable
            if !editable.isEmpty { addMenu.addItem(.separator()) }
            for list in editable {
                addMenu.addItem(ActionMenuItem(list.name) { playlists.add(ids, to: list.id) })
            }
            let addItem = NSMenuItem(title: "Zur Wiedergabeliste hinzufügen", action: nil, keyEquivalent: "")
            addItem.submenu = addMenu
            menu.addItem(addItem)
            menu.addItem(.separator())

            let commonRating = Set(targets.map(\.rating)).count == 1 ? targets[0].rating : nil
            let ratingMenu = NSMenu()
            for value in stride(from: 5, through: 0, by: -1) {
                let item = ActionMenuItem(value == 0 ? "Keine" : String(repeating: "★", count: value)) {
                    content.setRating(value, for: ids)
                }
                item.state = commonRating == value ? .on : .off
                ratingMenu.addItem(item)
            }
            let ratingItem = NSMenuItem(title: "Bewertung", action: nil, keyEquivalent: "")
            ratingItem.submenu = ratingMenu
            menu.addItem(ratingItem)

            let allStarred = targets.allSatisfy(\.isStarred)
            menu.addItem(ActionMenuItem(allStarred ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") {
                content.setStarred(!allStarred, for: ids)
            })

            if targets.count == 1, let row = targets.first {
                menu.addItem(.separator())
                let album = ActionMenuItem("Album anzeigen") {
                    reveal(BrowserSelection(artistKey: row.albumArtistKey, albumID: row.albumID))
                }
                album.isEnabled = row.albumID != nil
                menu.addItem(album)
                menu.addItem(ActionMenuItem("Interpret anzeigen") {
                    reveal(BrowserSelection(artistKey: row.albumArtistKey))
                })
            }

            menu.addItem(.separator())
            if let playlist = parent.playlist, playlist.canEdit {
                menu.addItem(ActionMenuItem("Aus Wiedergabeliste entfernen") { playlist.remove(targetRows) })
            }
            menu.addItem(ActionMenuItem("Kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Self.clipboardText(targets), forType: .string)
            })
        }
    }
}

// MARK: - Tabelle und Zellen

final class TrackTableView: NSTableView {
    private var isTrimming = false

    /// Passt die Spalten in den sichtbaren Ausschnitt ein.
    func fitColumns() {
        sizeToFit()
        trimOverflow()
    }

    /// Beim Verteilen der Breite bleibt je nach Fensterbreite ein halber Punkt übrig. Der reicht, damit unten
    /// eine Bildlaufleiste erscheint, obwohl alle Spalten Platz haben. Den Rest gibt die breiteste Spalte ab.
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
    /// Eingabetaste auf einer ausgewählten Zeile.
    var playHandler: ((Int) -> Void)?
    var spaceHandler: (() -> Void)?
    /// Entf-Taste und „Bearbeiten > Löschen“.
    var deleteHandler: (() -> Void)?
    var canDelete: (() -> Bool)?

    /// Die „Darstellungsoptionen“ gelten der Titelliste, die gerade zu sehen ist.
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
                // Die Leertaste gehört der Wiedergabe, nicht der Suche durch Tippen.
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

    /// Sterne und Herz reagieren schon auf den ersten Klick, auch in einer nicht ausgewählten Zeile.
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if responder is RatingControl || responder is FavoriteControl {
            return true
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }
}

/// Ziel eines Menüeintrags, das beim Auswählen einen Block ausführt.
final class MenuAction: NSObject {
    /// Frei verwendbares Kennzeichen, hier die Spalte im Menü des Tabellenkopfs.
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

/// Menüeintrag, der beim Auswählen einen Block ausführt.
func ActionMenuItem(_ title: String, key: String? = nil, handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(key: key, handler: handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
    item.target = action
    // `target` hält sein Ziel nicht fest, `representedObject` schon.
    item.representedObject = action
    return item
}

private final class TextCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("text")
    let label = NSTextField(labelWithString: "")
    /// Lautsprecher vor dem Titel, der gerade läuft; sonst ohne Breite.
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
        // Als `textField` folgt die Schrift der Auswahlfarbe der Zeile von selbst.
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

    /// Farbe der Schrift außerhalb einer hervorgehobenen Auswahl; dort ist sie immer weiß.
    var textColor: NSColor = .labelColor {
        didSet { applyColors() }
    }

    /// - Parameter animated: Die Schallwellen laufen, solange der Titel spielt.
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
        fatalError("Nur im Code erzeugt")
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
        fatalError("Nur im Code erzeugt")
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
        fatalError("Nur im Code erzeugt")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { control.isEmphasized = backgroundStyle == .emphasized }
    }
}

/// Zeichnet ein SF-Symbol in einer Farbe, mittig im Rechteck.
private func drawSymbol(_ name: String, pointSize: CGFloat, color: NSColor, in rect: NSRect) {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
    let size = image.size
    image.draw(in: NSRect(
        x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height
    ))
}

/// Fünf Sterne wie in der Titelliste von iTunes: klicken oder ziehen bewertet, ein Klick auf die aktuelle
/// Bewertung oder Ziehen nach links hinaus entfernt sie.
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
    /// Bewertung unter dem Mauszeiger, solange die Taste gedrückt ist.
    private var pending: Int? {
        didSet { if pending != oldValue { needsDisplay = true } }
    }
    private var didDrag = false

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Bewertung")
        toolTip = "Bewerten"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Nur im Code erzeugt")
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
                // Leere Plätze erscheinen erst unter dem Mauszeiger, sonst bliebe die Spalte unruhig.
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

    // Zellen werden wiederverwendet: Der Zustand unter dem Mauszeiger gehört zur alten Zeile.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        isHovering = false
        pending = nil
    }

    // MARK: Bedienungshilfen

    override func accessibilityValue() -> Any? {
        rating == 0 ? "Keine" : "\(rating) von 5 Sternen"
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

/// Herz zum Umschalten des Favoriten. Leer ist es nur unter dem Mauszeiger zu sehen.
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
        setAccessibilityLabel("Favorit")
        toolTip = "Favorit"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Nur im Code erzeugt")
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

// MARK: - Albumliste

/// Die Titel eines Albums in der Albumliste, in Tabellenzeilen samt Leerzeilen.
private struct AlbumGroup {
    var firstRow: Int
    var rowCount: Int
    var coverID: String?
}

/// Zeile der Albumliste: Linie über dem ersten Titel eines Albums, und die Auswahl beginnt erst hinter dem Cover.
private final class AlbumRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("albumRow")

    var startsGroup = false {
        didSet { if startsGroup != oldValue { needsDisplay = true } }
    }
    var isStriped = false {
        didSet { if isStriped != oldValue { needsDisplay = true } }
    }
    /// Feine Linie unter der Zeile.
    var showsLine = false {
        didSet { if showsLine != oldValue { needsDisplay = true } }
    }
    /// Rechter Rand der Cover-Spalte.
    var artworkEdge: CGFloat = 0 {
        didSet { if artworkEdge != oldValue { needsDisplay = true } }
    }

    /// Streifen und Auswahl beginnen hinter dem Cover und enden vor dem Rand, wie in der Titelliste.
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
        fatalError("Nur im Code erzeugt")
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
        // Zusammenhängende Auswahl: innen ohne runde Ecken, wie in der Titelliste.
        let half = rect.height / 2
        let upper = NSRect(x: rect.minX, y: isFlipped ? rect.minY : rect.midY, width: rect.width, height: half)
        let lower = NSRect(x: rect.minX, y: isFlipped ? rect.midY : rect.minY, width: rect.width, height: half)
        if isPreviousRowSelected { upper.fill() }
        if isNextRowSelected { lower.fill() }
    }
}

/// Die Cover der Albumliste. Sie schweben über der ersten Spalte, eines neben den Zeilen jedes sichtbaren Albums.
private final class ArtworkOverlay {
    private weak var table: NSTableView?
    private let covers: CoverArtCache
    private var groups: [AlbumGroup] = []
    /// Sichtbare Cover, nach dem Index ihres Albums.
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

    /// Stellt die Cover der sichtbaren Alben an ihren Platz und räumt die übrigen weg.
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

    /// Das Album, in dem diese Tabellenzeile liegt.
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
        // Über den Zeilen der Tabelle.
        layer?.zPosition = 1
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Nur im Code erzeugt")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// Klicks gehen an die Zeile darunter.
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
