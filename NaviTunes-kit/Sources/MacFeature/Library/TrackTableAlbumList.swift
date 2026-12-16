#if os(macOS)
import AppKit
import LibraryStore

// The album list: the song list with each album's cover to the left of its songs (`TrackTable.Artwork`).

/// The songs of one album in the album list, in table rows including empty rows.
struct AlbumGroup {
    var firstRow: Int
    var rowCount: Int
    var coverID: String?
}

/// Row of the album list: a line above an album's first song, and the selection starts only behind the cover.
final class AlbumRowView: NSTableRowView {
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
final class ArtworkOverlay {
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
