#if os(macOS)
import AppKit
import SwiftUI

struct FramedContextMenu: NSViewRepresentable {
    let radius: CGFloat
    var square = false
    let makeMenu: () -> NSMenu

    func makeNSView(context: Context) -> MenuView { MenuView() }

    func updateNSView(_ view: MenuView, context: Context) {
        view.radius = radius
        view.square = square
        view.build = makeMenu
    }

    final class MenuView: NSView {
        var build: (() -> NSMenu)?
        var radius: CGFloat = 0
        var square = false
        private var menuActive = false
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? { build?() }

        override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
            menuActive = true
            needsDisplay = true
        }

        override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
            menuActive = false
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            guard menuActive else { return }
            NSColor.controlAccentColor.setStroke()
            let rect = NSRect(x: 0, y: 0, width: bounds.width, height: square ? bounds.width : bounds.height)
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
            path.lineWidth = 2
            path.stroke()
        }
    }
}
#endif
