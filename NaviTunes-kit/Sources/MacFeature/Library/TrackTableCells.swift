#if os(macOS)
import AppKit

// The table view and the cells of the song list (`TrackTable`).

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
        if responder is RatingIndicator || responder is FavoriteControl {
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

final class TextCell: NSTableCellView {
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

/// Five stars as in the iTunes song list, as the system's rating indicator: clicking or dragging
/// rates, a click on the current rating removes it. Empty slots only appear while rating; otherwise
/// the column would look busy.
final class RatingIndicator: NSLevelIndicator {
    static let starWidth: CGFloat = 14

    /// The row's rating. The indicator shows it until the person changes it.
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
        // As in iTunes, choosing the current rating again removes it.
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
#endif
