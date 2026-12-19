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
struct LibraryScrollView<Content: View>: View {
    var showsPersistentScroller = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if showsPersistentScroller {
                        LegacyScroller()
                    } else {
                        OverlayScroller()
                    }
                }
        }
        .scrollIndicators(showsPersistentScroller ? .visible : .automatic, axes: .vertical)
    }
}

struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.configure()
    }

    final class Probe: NSView {
        private static let styles = NSMapTable<NSScrollView, NSKeyValueObservation>.weakToStrongObjects()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure()
        }

        func configure() {
            guard window != nil, let scrollView = enclosingScrollView else { return }
            if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
            guard Self.styles.object(forKey: scrollView) == nil else { return }
            let observation = scrollView.observe(\.scrollerStyle) { scrollView, _ in
                MainActor.assumeIsolated {
                    if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
                }
            }
            Self.styles.setObject(observation, forKey: scrollView)
        }
    }
}
#endif
