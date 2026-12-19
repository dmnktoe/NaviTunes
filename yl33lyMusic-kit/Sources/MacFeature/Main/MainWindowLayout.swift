#if os(macOS)
import AppKit
import SwiftUI
import Tokens

struct PlayerToolbarMetrics: Equatable {
    static let buttonWidth: CGFloat = 34
    static let groupInset = Spacing.xs
    static let groupSpacing = Spacing.m
    static let speakerWidth: CGFloat = 14
    static let volumeInset = Spacing.s
    static let separatorWidth = Spacing.xs
    static let expandedViewWidth: CGFloat = 152
    static let trailingActionWidth: CGFloat = 44

    private static let minimumDisplayWidth: CGFloat = 136
    private static let maximumDisplayWidth: CGFloat = 520
    private static let minimumVolumeWidth: CGFloat = 32
    private static let maximumVolumeWidth: CGFloat = 88
    private static let fixedWidth = 6 * buttonWidth + 4 * groupInset + 2 * groupSpacing
        + speakerWidth + Spacing.s + 2 * volumeInset + separatorWidth

    let displayWidth: CGFloat
    let volumeWidth: CGFloat
    let pageTitleWidth: CGFloat
    let showsViewModes: Bool

    init(detailWidth: CGFloat) {
        let width = detailWidth.rounded(.down)
        pageTitleWidth = min(140, max(0, (width - 900) / 3).rounded(.down))
        showsViewModes = width >= 1260
        let navigationWidth = 76 + pageTitleWidth
        let viewModeWidth = (showsViewModes ? Self.expandedViewWidth : 32) + Self.trailingActionWidth
        let chrome = 2 * max(navigationWidth, viewModeWidth) + 32
        let available = width - chrome - Self.fixedWidth
        let expandable = max(0, available - Self.minimumDisplayWidth - Self.minimumVolumeWidth)
        volumeWidth = min(Self.maximumVolumeWidth, Self.minimumVolumeWidth + (expandable / 6).rounded(.down))
        displayWidth = min(Self.maximumDisplayWidth, max(Self.minimumDisplayWidth, available - volumeWidth))
    }
}

@Observable
final class MainWindowLayout {
    private(set) var playerMetrics = PlayerToolbarMetrics(detailWidth: 0)
    private(set) var homeColumns = HomeView.Columns(width: 0)

    @ObservationIgnored private var isLiveResizing = false
    @ObservationIgnored private var detailWidth: CGFloat = 0

    func update(detailWidth: CGFloat) {
        guard detailWidth.isFinite, detailWidth > 0 else { return }
        self.detailWidth = detailWidth
        let metrics = PlayerToolbarMetrics(detailWidth: detailWidth)
        if metrics != playerMetrics { playerMetrics = metrics }
        if !isLiveResizing { updateHomeColumns() }
    }

    func beginLiveResize() {
        isLiveResizing = true
    }

    func endLiveResize() {
        isLiveResizing = false
        updateHomeColumns()
    }

    private func updateHomeColumns() {
        let columns = HomeView.Columns(width: detailWidth)
        if homeColumns != columns { homeColumns = columns }
    }
}

struct WindowResizeProbe: NSViewRepresentable {
    let layout: MainWindowLayout

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.layout = layout
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.layout = layout
    }

    final class Probe: NSView {
        weak var layout: MainWindowLayout?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            layout?.beginLiveResize()
        }

        override func viewDidEndLiveResize() {
            super.viewDidEndLiveResize()
            layout?.endLiveResize()
        }
    }
}

#endif
