#if os(macOS)
import AppKit
import SwiftUI

struct LegacyScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        private static let holds = NSMapTable<NSScrollView, NSKeyValueObservation>.weakToStrongObjects()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let scrollView = enclosingScrollView,
                  Self.holds.object(forKey: scrollView) == nil else { return }
            scrollView.hasHorizontalScroller = false
            scrollView.hasVerticalScroller = true
            scrollView.autohidesScrollers = false
            scrollView.scrollerStyle = .legacy
            let observation = scrollView.observe(\.scrollerStyle) { scrollView, _ in
                MainActor.assumeIsolated {
                    if scrollView.scrollerStyle != .legacy { scrollView.scrollerStyle = .legacy }
                }
            }
            Self.holds.setObject(observation, forKey: scrollView)
        }
    }
}
#endif
