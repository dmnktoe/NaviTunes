#if os(macOS)
import AppKit
import DesignSystem
import yl33lyMusicCore
import SwiftUI
import Tokens

struct Scrubber: NSViewRepresentable {
    let position: TimeInterval
    let duration: TimeInterval
    let downloaded: Double?
    let ink: NSColor
    var isAccent = true
    var isLoading = false
    let onSeek: (TimeInterval) -> Void

    func makeNSView(context: Context) -> ScrubberControl {
        let control = ScrubberControl()
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.required, for: .vertical)
        return control
    }

    func updateNSView(_ control: ScrubberControl, context: Context) {
        control.ink = ink
        control.isAccent = isAccent
        control.isLoading = isLoading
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
    var isAccent = true {
        didSet { if isAccent != oldValue { colorize() } }
    }
    var isLoading = false {
        didSet { if isLoading != oldValue { animateSweep() } }
    }
    var onSeek: ((TimeInterval) -> Void)?

    private var dragged: Double?
    private var isHovered = false

    private let track = CALayer()
    private let buffer = CALayer()
    private let fill = CAGradientLayer()
    private let knob = CALayer()
    private let sweepClip = CALayer()
    private let sweep = CAGradientLayer()

    static let knobSize: CGFloat = 12
    static let restingHeight: CGFloat = 3
    static let activeHeight: CGFloat = 5

    private enum Motion {
        case instant
        case glide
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
        knob.borderWidth = Stroke.hairline
        sweepClip.masksToBounds = true
        sweepClip.opacity = 0
        sweep.startPoint = CGPoint(x: 0, y: 0.5)
        sweep.endPoint = CGPoint(x: 1, y: 0.5)
        sweep.locations = [0, 0.7, 1]
        sweepClip.addSublayer(sweep)
        for sublayer in [track, buffer, sweepClip, fill, knob] { layer?.addSublayer(sublayer) }
        colorize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Created in code only")
    }

    override var mouseDownCanMoveWindow: Bool { false }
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
            let accent = Palette.accentNSColor
            track.backgroundColor = ink.withAlphaComponent(0.14).cgColor
            buffer.backgroundColor = ink.withAlphaComponent(0.14).cgColor
            if isAccent {
                fill.colors = [
                    accent.cgColor,
                    (accent.blended(withFraction: 0.35, of: .white) ?? accent).cgColor,
                ]
            } else {
                let solid = ink.withAlphaComponent(Self.inkFill).cgColor
                fill.colors = [solid, solid]
            }
            sweep.colors = [
                ink.withAlphaComponent(0).cgColor,
                ink.withAlphaComponent(Self.sweepPeak).cgColor,
                ink.withAlphaComponent(0).cgColor,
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

    private func place(_ motion: Motion) {
        let active = isHovered || dragged != nil
        let inset = Self.knobSize / 2
        let height = active ? Self.activeHeight : Self.restingHeight
        let width = max(0, bounds.width - 2 * inset)
        let y = bounds.midY - height / 2
        let share = fraction
        let size = duration > 0 && active ? Self.knobSize : 0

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
        sweepClip.frame = track.frame
        sweepClip.cornerRadius = height / 2
        sweep.frame = CGRect(x: 0, y: 0, width: width * Self.sweepBand, height: height)
        CATransaction.commit()
        if motion == .instant, isLoading { animateSweep() }
    }

    private func animateSweep() {
        sweep.removeAllAnimations()
        sweepClip.removeAllAnimations()
        sweepClip.opacity = isLoading ? 1 : 0
        guard isLoading else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.3
            pulse.toValue = 1
            pulse.duration = Self.sweepPeriod / 2
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            sweepClip.add(pulse, forKey: "pulse")
            return
        }
        let band = sweep.bounds.width
        let travel = CABasicAnimation(keyPath: "position.x")
        travel.fromValue = -band / 2
        travel.toValue = sweepClip.bounds.width + band / 2
        travel.duration = Self.sweepPeriod
        travel.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        travel.repeatCount = .infinity
        sweep.add(travel, forKey: "sweep")
    }

    private static let inkFill: CGFloat = 0.85
    private static let sweepPeak: CGFloat = 0.55
    private static let sweepBand: CGFloat = 0.45
    private static let sweepPeriod: CFTimeInterval = 1.4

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
        let width = max(1, bounds.width - Self.knobSize)
        return Double(min(max((x - Self.knobSize / 2) / width, 0), 1))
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

