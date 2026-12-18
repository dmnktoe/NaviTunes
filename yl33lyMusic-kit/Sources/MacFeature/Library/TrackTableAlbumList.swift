#if os(macOS)
import AppKit
import LibraryStore
import Tokens

struct AlbumGroup {
    var firstRow: Int
    var rowCount: Int
    var coverID: String?
    var title: String
    var artist: String
    var details: String
}

struct AlbumCaptionMetrics: Equatable {
    var titleFont: NSFont
    var detailFont: NSFont

    init(fontSize: CGFloat) {
        titleFont = NSFont.systemFont(ofSize: fontSize - 1, weight: .semibold)
        detailFont = NSFont.systemFont(ofSize: fontSize - 2)
    }

    static let gap: CGFloat = 8
    static let lineGap: CGFloat = 1
    static let minimumCover: CGFloat = 80

    var height: CGFloat {
        Self.gap + 2 * Self.lineHeight(titleFont) + 2 * Self.lineHeight(detailFont) + 2 * Self.lineGap
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        (font.ascender - font.descender + font.leading).rounded(.up)
    }
}

final class AlbumRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("albumRow")

    var showsMenuOutline = false {
        didSet { needsDisplay = true }
    }
    var startsGroup = false {
        didSet { if startsGroup != oldValue { needsDisplay = true } }
    }
    var isStriped = false {
        didSet { if isStriped != oldValue { needsDisplay = true } }
    }
    var showsLine = false {
        didSet { if showsLine != oldValue { needsDisplay = true } }
    }
    var artworkEdge: CGFloat = 0 {
        didSet { if artworkEdge != oldValue { needsDisplay = true } }
    }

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
        if showsMenuOutline {
            NSColor.controlAccentColor.setStroke()
            let outline = NSBezierPath(roundedRect: contentRect.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
            outline.lineWidth = 2
            outline.stroke()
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
        let half = rect.height / 2
        let upper = NSRect(x: rect.minX, y: isFlipped ? rect.minY : rect.midY, width: rect.width, height: half)
        let lower = NSRect(x: rect.minX, y: isFlipped ? rect.midY : rect.minY, width: rect.width, height: half)
        if isPreviousRowSelected { upper.fill() }
        if isNextRowSelected { lower.fill() }
    }
}

final class ArtworkOverlay {
    private weak var table: NSTableView?
    private let covers: CoverArtCache
    private var groups: [AlbumGroup] = []
    private var shown: [Int: ArtworkView] = [:]
    private var spare: [ArtworkView] = []
    private var captions: [Int: AlbumCaptionView] = [:]
    private var spareCaptions: [AlbumCaptionView] = []
    var coverSize: CGFloat = 0
    var metrics = AlbumCaptionMetrics(fontSize: NSFont.systemFontSize) {
        didSet {
            guard metrics != oldValue else { return }
            for caption in captions.values { caption.metrics = metrics }
        }
    }

    init(table: NSTableView, covers: CoverArtCache) {
        self.table = table
        self.covers = covers
    }

    func reload(_ groups: [AlbumGroup]) {
        for view in shown.values { recycle(view) }
        shown.removeAll()
        for caption in captions.values { recycle(caption) }
        captions.removeAll()
        self.groups = groups
        layout()
    }

    func layout() {
        guard let table else { return }
        var needed = Set<Int>()
        var captioned = Set<Int>()
        let column = table.column(withIdentifier: TrackTable.Artwork.column)
        let range = table.rows(in: table.visibleRect)
        if column >= 0, !groups.isEmpty, range.length > 0, !table.tableColumns[column].isHidden {
            let columnRect = table.rect(ofColumn: column)
            var index = groupIndex(containing: range.location)
            while index < groups.count, groups[index].firstRow < range.location + range.length {
                let group = groups[index]
                let top = table.rect(ofRow: group.firstRow)
                let bottom = table.rect(ofRow: group.firstRow + group.rowCount - 1)
                let width = min(coverSize, columnRect.width - 2 * TrackTable.Artwork.sidePadding)
                let hasCaption = coverSize >= AlbumCaptionMetrics.minimumCover
                let room = bottom.maxY - top.minY - 2 * TrackTable.Artwork.topPadding - (hasCaption ? metrics.height : 0)
                let side = max(0, min(width, room))
                let frame = NSRect(
                    x: columnRect.minX + (columnRect.width - side) / 2, y: top.minY + TrackTable.Artwork.topPadding,
                    width: side, height: side
                )
                let view = shown[index] ?? make(at: index, in: table)
                if view.frame != frame { view.frame = frame }
                view.show(group.coverID, covers: covers)
                needed.insert(index)
                if hasCaption {
                    let caption = captions[index] ?? makeCaption(at: index, in: table)
                    let captionFrame = NSRect(
                        x: frame.minX, y: frame.maxY + AlbumCaptionMetrics.gap,
                        width: frame.width, height: metrics.height - AlbumCaptionMetrics.gap
                    )
                    if caption.frame != captionFrame { caption.frame = captionFrame }
                    caption.show(group)
                    captioned.insert(index)
                }
                index += 1
            }
        }
        for index in shown.keys where !needed.contains(index) {
            if let view = shown.removeValue(forKey: index) { recycle(view) }
        }
        for index in captions.keys where !captioned.contains(index) {
            if let caption = captions.removeValue(forKey: index) { recycle(caption) }
        }
    }

    func menu(at point: NSPoint, build: (AlbumGroup) -> NSMenu?) -> NSMenu? {
        guard let (index, cover) = shown.first(where: { $0.value.frame.contains(point) }),
              let menu = build(groups[index]) else { return nil }
        menu.delegate = cover
        return menu
    }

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

    private func makeCaption(at index: Int, in table: NSTableView) -> AlbumCaptionView {
        let caption = spareCaptions.popLast() ?? AlbumCaptionView()
        caption.metrics = metrics
        caption.isHidden = false
        if caption.superview !== table { table.addSubview(caption) }
        captions[index] = caption
        return caption
    }

    private func recycle(_ caption: AlbumCaptionView) {
        caption.isHidden = true
        spareCaptions.append(caption)
    }
}

private final class AlbumCaptionView: NSView {
    private let title = AlbumCaptionView.label(lines: 2, color: .labelColor)
    private let artist = AlbumCaptionView.label(lines: 1, color: .secondaryLabelColor)
    private let details = AlbumCaptionView.label(lines: 1, color: .tertiaryLabelColor)
    private var shown: (title: String, artist: String, details: String)?

    var metrics = AlbumCaptionMetrics(fontSize: NSFont.systemFontSize) {
        didSet {
            guard metrics != oldValue else { return }
            title.font = metrics.titleFont
            artist.font = metrics.detailFont
            details.font = metrics.detailFont
            needsLayout = true
        }
    }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.zPosition = 1
        for label in [title, artist, details] { addSubview(label) }
        title.font = metrics.titleFont
        artist.font = metrics.detailFont
        details.font = metrics.detailFont
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ group: AlbumGroup) {
        guard shown?.title != group.title || shown?.artist != group.artist || shown?.details != group.details else { return }
        shown = (group.title, group.artist, group.details)
        title.stringValue = group.title
        artist.stringValue = group.artist
        details.stringValue = group.details
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        var y: CGFloat = 0
        for label in [title, artist, details] where !label.stringValue.isEmpty {
            label.preferredMaxLayoutWidth = width
            let height = min(label.fittingSize.height, AlbumCaptionMetrics.lineHeight(label.font ?? metrics.detailFont) * CGFloat(label.maximumNumberOfLines))
            label.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height + AlbumCaptionMetrics.lineGap
        }
        for label in [title, artist, details] { label.isHidden = label.stringValue.isEmpty }
    }

    private static func label(lines: Int, color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.maximumNumberOfLines = lines
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        label.textColor = color
        label.isSelectable = false
        return label
    }
}

private final class ArtworkView: NSView, NSMenuDelegate {
    private var menuActive = false {
        didSet { needsDisplay = true }
    }

    func menuWillOpen(_ menu: NSMenu) { menuActive = true }
    func menuDidClose(_ menu: NSMenu) { menuActive = false }

    private var task: Task<Void, Never>?
    private var coverID: String?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.borderWidth = Stroke.hairline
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
        layer?.borderColor = (menuActive ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
        layer?.borderWidth = menuActive ? 2 : Stroke.hairline
    }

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
        menuActive = false
        task?.cancel()
        task = nil
        coverID = nil
        layer?.contents = nil
    }
}
#endif

