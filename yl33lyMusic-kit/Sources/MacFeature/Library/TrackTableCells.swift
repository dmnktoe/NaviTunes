#if os(macOS)
import AppKit
import DesignSystem
import SwiftUI
import LibraryStore
import Tokens

final class TrackTableView: NSTableView {
    private var isTrimming = false
    var coverMenu: ((NSPoint) -> NSMenu?)?

    private(set) var albumMenuRow: Int?
    private weak var menuRow: AlbumRowView?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        if let coverMenu = coverMenu?(point) { return coverMenu }
        let index = row(at: point)
        guard index >= 0, let row = rowView(atRow: index, makeIfNecessary: false) as? AlbumRowView,
              row.artworkEdge > 0 else { return super.menu(for: event) }
        // NSTableView.menu(for:) installs a full-width ring behind the artwork.
        albumMenuRow = index
        menuRow = row
        return menu
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        guard menu === self.menu else { return }
        guard let albumMenuRow else { return super.willOpenMenu(menu, with: event) }
        menuRow?.showsMenuOutline = !selectedRowIndexes.contains(albumMenuRow)
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        guard menu === self.menu else { return }
        guard albumMenuRow != nil else { return super.didCloseMenu(menu, with: event) }
        menuRow?.showsMenuOutline = false
        menuRow = nil
        albumMenuRow = nil
    }

    var hoverChanged: ((_ old: Int, _ new: Int) -> Void)?
    private(set) var hoveredRow = -1 {
        didSet { if hoveredRow != oldValue { hoverChanged?(oldValue, hoveredRow) } }
    }

    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        trackHover(event)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        trackHover(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoveredRow = -1
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        trackHover(event)
    }

    private func trackHover(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoveredRow = visibleRect.contains(point) ? row(at: point) : -1
    }

    func fitColumns() {
        sizeToFit()
        trimOverflow()
    }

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
    var playHandler: ((Int) -> Void)?
    var spaceHandler: (() -> Void)?
    var deleteHandler: (() -> Void)?
    var canDelete: (() -> Bool)?

    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            if isCovered {
                if window?.firstResponder === self { window?.makeFirstResponder(nil) }
            } else {
                registerForViewOptions()
            }
        }
    }

    override var acceptsFirstResponder: Bool {
        !isCovered && super.acceptsFirstResponder
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if !isCovered { registerForViewOptions() }
    }

    private func registerForViewOptions() {
        guard window != nil else { return }
        ViewOptionsPresenter.shared.table = self
        ViewOptionsPresenter.shared.columnsRevision += 1
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty {
            switch event.keyCode {
            case 36 where selectedRow >= 0, 76 where selectedRow >= 0:
                playHandler?(selectedRow)
                return
            case 49:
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

    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if responder is RatingIndicator || responder is FavoriteControl {
            return true
        }
        if let links = responder as? LinksField, let event {
            return links.link(at: links.convert(event.locationInWindow, from: nil)) != nil
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }
}

final class TrackScrollView: NSScrollView {
    var scrollsWithParent = false

    override func scrollWheel(with event: NSEvent) {
        if scrollsWithParent, let outerScrollView = enclosingScrollView,
           !hasHorizontalScroller || abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
            outerScrollView.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    override var scrollerStyle: NSScroller.Style {
        get { .legacy }
        set { super.scrollerStyle = .legacy }
    }

    override func tile() {
        super.tile()
        let visibleWidth = contentSize.width
        let requiredWidth: CGFloat
        if let table = documentView as? NSTableView,
           let last = table.tableColumns.lastIndex(where: { !$0.isHidden }) {
            requiredWidth = table.rect(ofColumn: last).maxX
        } else {
            requiredWidth = documentView?.frame.width ?? 0
        }
        let overflows = requiredWidth > visibleWidth + 1
        if hasHorizontalScroller != overflows { hasHorizontalScroller = overflows }
    }
}

final class MenuAction: NSObject {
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

extension NSMenuItem {
    func setMenuSymbol(_ name: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        preferredImageVisibility = .visible
    }
}

func ActionMenuItem(_ title: String, systemImage: String? = nil, key: String? = nil, handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(key: key, handler: handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
    if let systemImage { item.setMenuSymbol(systemImage) }
    item.target = action
    item.representedObject = action
    return item
}

final class CompactTrackCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("compactTrack")
    private let host = NSHostingView(rootView: AnyView(EmptyView()))

    private struct Content {
        let track: TrackRow
        let covers: CoverArtCache
        let isCurrent: Bool
        let subtitle: TrackLabelStyle.Subtitle
        let openArtist: (String) -> Void
        let openAlbum: (String) -> Void
    }

    private var content: Content?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            host.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Created in code only") }

    func configure(
        track: TrackRow, covers: CoverArtCache, isCurrent: Bool, subtitle: TrackLabelStyle.Subtitle,
        openArtist: @escaping (String) -> Void, openAlbum: @escaping (String) -> Void
    ) {
        content = Content(track: track, covers: covers, isCurrent: isCurrent, subtitle: subtitle, openArtist: openArtist, openAlbum: openAlbum)
        updateLabel()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { if backgroundStyle != oldValue { updateLabel() } }
    }

    private func updateLabel() {
        guard let content else { return }
        let emphasized = backgroundStyle == .emphasized
        host.rootView = AnyView(
            TrackLabel(
                track: content.track, covers: content.covers, isCurrent: content.isCurrent,
                openArtist: { content.openArtist($0.key) }
            )
            .albumNavigation(content.openAlbum)
            .rowSelection(emphasized)
            .id(content.track.id)
            .environment(\.backgroundProminence, emphasized ? .increased : .standard)
            .environment(\.trackLabelStyle, TrackLabelStyle(subtitle: content.subtitle, showsDuration: false, showsFavorite: false))
        )
    }
}

final class TextCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("text")
    let label = NSTextField(labelWithString: "")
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
        icon.contentTintColor = Palette.accentNSColor
        icon.isHidden = true
        addSubview(icon)
        addSubview(label)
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

    var textColor: NSColor = .labelColor {
        didSet { applyColors() }
    }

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
        icon.contentTintColor = emphasized ? .alternateSelectedControlTextColor : Palette.accentNSColor
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }
}

final class LinksCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("links")
    let field = LinksField()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(field)
        textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { field.isEmphasized = backgroundStyle == .emphasized }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }
}

final class LinksField: NSTextField {
    var links: [String] = [] {
        didSet {
            hovered = nil
            render()
        }
    }
    var fallback = "" {
        didSet { render() }
    }
    var onOpen: ((Int) -> Void)?
    var isEmphasized = false {
        didSet { if isEmphasized != oldValue { render() } }
    }
    private var hovered: Int? {
        didSet { if hovered != oldValue { render() } }
    }
    private var pressed: Int?
    private var spans: [ClosedRange<CGFloat>] = []

    private static let textInset: CGFloat = 2

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        lineBreakMode = .byTruncatingTail
        cell?.truncatesLastVisibleLine = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var font: NSFont? {
        didSet { render() }
    }

    func link(at point: NSPoint) -> Int? {
        let x = point.x - Self.textInset
        guard bounds.contains(point), x <= bounds.width - Self.textInset * 2 else { return nil }
        return spans.firstIndex { $0.contains(x) }
    }

    private func render() {
        let color = isEmphasized ? NSColor.alternateSelectedControlTextColor : NSColor.secondaryLabelColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        guard !links.isEmpty else {
            spans = []
            attributedStringValue = NSAttributedString(string: fallback, attributes: attributes)
            return
        }
        let text = NSMutableAttributedString()
        var spans: [ClosedRange<CGFloat>] = []
        for (index, name) in links.enumerated() {
            if index > 0 {
                text.append(NSAttributedString(string: ", ", attributes: attributes))
            }
            let start = text.size().width
            var linkAttributes = attributes
            if index == hovered {
                linkAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            text.append(NSAttributedString(string: name, attributes: linkAttributes))
            spans.append(start...text.size().width)
        }
        self.spans = spans
        attributedStringValue = text
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        let visible = bounds.width - Self.textInset
        for span in spans where span.lowerBound < visible {
            addCursorRect(
                NSRect(x: Self.textInset + span.lowerBound, y: 0, width: min(span.upperBound, visible) - span.lowerBound, height: bounds.height),
                cursor: .pointingHand
            )
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        hovered = link(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hovered = nil
    }

    override func mouseDown(with event: NSEvent) {
        pressed = link(at: convert(event.locationInWindow, from: nil))
        if pressed == nil { super.mouseDown(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed, pressed == link(at: convert(event.locationInWindow, from: nil)), links.indices.contains(pressed) else {
            return
        }
        onOpen?(pressed)
    }
}

final class RatingCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("rating")
    let control = RatingIndicator()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            control.centerYAnchor.constraint(equalTo: centerYAnchor),
            control.widthAnchor.constraint(equalToConstant: RatingIndicator.starWidth * 5),
            control.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }
}

final class FavoriteCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("favorite")
    let control = FavoriteControl()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        NSLayoutConstraint.activate([
            control.centerXAnchor.constraint(equalTo: centerXAnchor),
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

private func drawSymbol(_ name: String, pointSize: CGFloat, color: NSColor, in rect: NSRect) {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
    let size = image.size
    image.draw(in: NSRect(
        x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height
    ))
}

final class RatingIndicator: NSLevelIndicator {
    static let starWidth: CGFloat = 14

    var rating = 0 {
        didSet { integerValue = rating }
    }
    var onChange: ((Int) -> Void)?

    init() {
        super.init(frame: .zero)
        levelIndicatorStyle = .rating
        minValue = 0
        maxValue = 5
        isEditable = true
        placeholderVisibility = .whileEditing
        target = self
        action = #selector(ratingChanged(_:))
        setAccessibilityLabel(String(localized: "Rating"))
        toolTip = String(localized: "Rate")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    @objc private func ratingChanged(_ sender: Any?) {
        let chosen = integerValue
        let new = chosen == rating ? 0 : chosen
        guard new != rating else {
            integerValue = rating
            return
        }
        rating = new
        onChange?(new)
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

final class FavoriteControl: NSControl {
    var isStarred = false {
        didSet { if isStarred != oldValue { needsDisplay = true } }
    }
    var onChange: ((Bool) -> Void)?
    var isEmphasized = false {
        didSet { if isEmphasized != oldValue { needsDisplay = true } }
    }
    var isRowHovered = false {
        didSet { if isRowHovered != oldValue { needsDisplay = true } }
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
            drawSymbol("heart.fill", pointSize: 11, color: isEmphasized ? .alternateSelectedControlTextColor : Palette.accentNSColor, in: bounds)
        } else if isHovering || isRowHovered {
            let color: NSColor = isEmphasized ? .alternateSelectedControlTextColor : isHovering ? .labelColor : .secondaryLabelColor
            drawSymbol("heart", pointSize: 11, color: color, in: bounds)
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
#endif

