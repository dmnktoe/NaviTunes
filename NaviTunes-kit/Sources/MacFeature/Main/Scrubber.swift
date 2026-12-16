#if os(macOS)
import AppKit
import DesignSystem
import NaviTunesCore
import SwiftUI

/// The scrubber in the LCD: shows how much of the song has played and loaded; clicking or dragging seeks.
/// The played part carries the app color; the handle is a white bead that grows under the pointer.
///
/// An AppKit view because the toolbar belongs to the window title, where dragging would otherwise move the window.
struct Scrubber: NSViewRepresentable {
    let position: TimeInterval
    let duration: TimeInterval
    /// Loaded fraction, `nil` if unknown.
    let downloaded: Double?
    let ink: NSColor
    let onSeek: (TimeInterval) -> Void

    func makeNSView(context: Context) -> ScrubberControl {
        let control = ScrubberControl()
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: ScrubberControl, context: Context) {
        control.ink = ink
        control.duration = duration
        control.downloaded = downloaded
        control.position = position
        control.onSeek = onSeek
    }
}

final class ScrubberControl: NSView {
    var position: TimeInterval = 0 {
        didSet { if position != oldValue, dragged == nil { place(.glide) } }
    }
    var duration: TimeInterval = 0 {
        didSet { if duration != oldValue { place(.instant) } }
    }
    var downloaded: Double? {
        didSet { if downloaded != oldValue { place(.instant) } }
    }
    var ink = NSColor.labelColor {
        didSet { if ink != oldValue { colorize() } }
    }
    var onSeek: ((TimeInterval) -> Void)?

    /// Position under the pointer while dragging, as a fraction.
    private var dragged: Double?
    private var isHovered = false

    // Four layers: groove, loaded part, played part with gradient, and the bead as the handle.
    private let track = CALayer()
    private let buffer = CALayer()
    private let fill = CAGradientLayer()
    private let knob = CALayer()

    /// The bead is small while nobody touches it and grows under the pointer.
    private static let knob: CGFloat = 12
    private static let restingKnob: CGFloat = 8
    private static let accent = NSColor(named: "AccentColor") ?? .controlAccentColor

    private enum Motion {
        case instant
        /// The handle glides to the new position.
        case glide
        /// Under the pointer: groove and bead grow.
        case grow
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = CALayer()
        wantsLayer = true
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.masksToBounds = true
        knob.shadowOpacity = 0.35
        knob.shadowRadius = 1.5
        knob.shadowOffset = CGSize(width: 0, height: -0.5)
        knob.borderWidth = 0.5
        for sublayer in [track, buffer, fill, knob] { layer?.addSublayer(sublayer) }
        colorize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var mouseDownCanMoveWindow: Bool { false }
    // The colors follow the appearance.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colorize()
    }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 11) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var fraction: Double {
        dragged ?? (duration > 0 ? min(max(position / duration, 0), 1) : 0)
    }

    private func colorize() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let accent = Self.accent
            track.backgroundColor = ink.withAlphaComponent(0.14).cgColor
            buffer.backgroundColor = ink.withAlphaComponent(0.14).cgColor
            // The played part gets lighter toward the handle.
            fill.colors = [
                accent.cgColor,
                (accent.blended(withFraction: 0.35, of: .white) ?? accent).cgColor,
            ]
            knob.backgroundColor = NSColor.white.cgColor
            knob.borderColor = NSColor.black.withAlphaComponent(0.14).cgColor
            knob.shadowColor = NSColor.black.cgColor
            CATransaction.commit()
        }
    }

    override func layout() {
        super.layout()
        place(.instant)
    }

    /// Puts the groove, the played part and the bead in place.
    private func place(_ motion: Motion) {
        let active = isHovered || dragged != nil
        let inset = Self.knob / 2
        let height: CGFloat = active ? 5 : 3
        let width = max(0, bounds.width - 2 * inset)
        let y = bounds.midY - height / 2
        let share = fraction
        let size = duration > 0 ? (active ? Self.knob : Self.restingKnob) : 0

        CATransaction.begin()
        switch motion {
        case .instant:
            CATransaction.setDisableActions(true)
        case .glide:
            CATransaction.setAnimationDuration(0.25)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        case .grow:
            CATransaction.setAnimationDuration(0.18)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        }
        track.frame = CGRect(x: inset, y: y, width: width, height: height)
        track.cornerRadius = height / 2
        buffer.isHidden = downloaded == nil || (downloaded ?? 1) >= 1
        buffer.frame = CGRect(x: inset, y: y, width: width * min(max(downloaded ?? 0, 0), 1), height: height)
        buffer.cornerRadius = height / 2
        fill.frame = CGRect(x: inset, y: y, width: width * share, height: height)
        fill.cornerRadius = height / 2
        knob.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        knob.cornerRadius = size / 2
        knob.position = CGPoint(x: inset + width * share, y: bounds.midY)
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        place(.grow)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        place(.grow)
    }

    private func share(at event: NSEvent) -> Double {
        let x = convert(event.locationInWindow, from: nil).x
        let width = max(1, bounds.width - Self.knob)
        return Double(min(max((x - Self.knob / 2) / width, 0), 1))
    }

    override func mouseDown(with event: NSEvent) {
        guard duration > 0 else { return }
        dragged = share(at: event)
        place(.grow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragged != nil else { return }
        dragged = share(at: event)
        place(.instant)
    }

    override func mouseUp(with event: NSEvent) {
        guard let dragged else { return }
        // Until the player reports the new position, the handle stays where it was released.
        position = dragged * duration
        self.dragged = nil
        place(.grow)
        onSeek?(position)
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { String(localized: "Playback position") }
    override func accessibilityValue() -> Any? {
        String(localized: "\(Formats.trackTime(seconds: Int(position))) of \(Formats.trackTime(seconds: Int(duration)))")
    }

    override func accessibilityPerformIncrement() -> Bool {
        onSeek?(min(duration, position + 10))
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onSeek?(max(0, position - 10))
        return true
    }
}
#endif
