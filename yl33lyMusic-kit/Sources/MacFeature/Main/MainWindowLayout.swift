#if os(macOS)
import AppKit
import SwiftUI
import Tokens

struct PlayerToolbarMetrics: Equatable {
    static let buttonWidth: CGFloat = 34
    static let groupInset = Spacing.xs
    static let groupSpacing = Spacing.m
    static let leadingInset = Spacing.s
    static let speakerWidth: CGFloat = 14
    static let volumeInset = Spacing.s
    static let separatorWidth = Spacing.xs
    static let expandedViewWidth: CGFloat = 152
    static let trailingActionWidth = buttonWidth + separatorWidth + 2 * groupInset

    private static let navigationWidth: CGFloat = 76
    private static let transportWidth = 3 * buttonWidth + 2 * groupInset
    private static let edgeReserve: CGFloat = 32
    static let collapseViewModesWidth: CGFloat = 1240
    static let expandViewModesWidth: CGFloat = 1280

    private static let minimumDisplayWidth: CGFloat = 116
    private static let maximumDisplayWidth: CGFloat = 520
    private static let minimumVolumeWidth: CGFloat = 32
    private static let maximumVolumeWidth: CGFloat = 88
    private static let playerFixedWidth = 3 * buttonWidth + 2 * groupInset + groupSpacing
        + speakerWidth + Spacing.s + 2 * volumeInset + separatorWidth

    static let compactViewWidth = buttonWidth

    let displayWidth: CGFloat
    let volumeWidth: CGFloat
    let pageTitleWidth: CGFloat

    var pageTitleOpacity: Double { min(1, max(0, (pageTitleWidth - 60) / 24)) }

    init(detailWidth: CGFloat) {
        let width = max(0, detailWidth)
        pageTitleWidth = min(140, max(0, (width - 900) * 0.30))
        let viewExpansion = min(1, max(0, (width - 960) / (Self.collapseViewModesWidth - 960)))
        let viewModeReserve = Self.compactViewWidth + viewExpansion * (Self.expandedViewWidth - Self.compactViewWidth)

        let leadingWidth = Self.leadingInset + Self.navigationWidth + pageTitleWidth + 2 * Self.groupSpacing + Self.transportWidth
        let trailingWidth = viewModeReserve + Self.trailingActionWidth
        let minimumChrome = leadingWidth + trailingWidth + Self.edgeReserve
        let available = width - minimumChrome - Self.playerFixedWidth
        let expandable = max(0, available - Self.minimumDisplayWidth - Self.minimumVolumeWidth)
        volumeWidth = min(Self.maximumVolumeWidth, Self.minimumVolumeWidth + expandable / 6)
        displayWidth = min(Self.maximumDisplayWidth, max(Self.minimumDisplayWidth, available - volumeWidth))
    }
}

@Observable
final class MainWindowLayout {
    private(set) var playerMetrics = PlayerToolbarMetrics(detailWidth: 0)
    private(set) var showsExpandedViewModes = false
    private(set) var homeColumns = HomeView.Columns(width: 0)

    private(set) var isLiveResizing = false
    @ObservationIgnored private var detailWidth: CGFloat = 0

    func update(detailWidth: CGFloat) {
        guard detailWidth.isFinite, detailWidth > 0 else { return }
        self.detailWidth = detailWidth
        let metrics = PlayerToolbarMetrics(detailWidth: detailWidth)
        if metrics != playerMetrics { playerMetrics = metrics }
        updateViewModes()
        if !isLiveResizing { updateHomeColumns() }
    }

    func beginLiveResize() {
        isLiveResizing = true
    }

    func endLiveResize() {
        isLiveResizing = false
        updateViewModes()
        updateHomeColumns()
    }

    private func updateViewModes() {
        if showsExpandedViewModes {
            if detailWidth < PlayerToolbarMetrics.collapseViewModesWidth { showsExpandedViewModes = false }
        } else if !isLiveResizing, detailWidth >= PlayerToolbarMetrics.expandViewModesWidth {
            showsExpandedViewModes = true
        }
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
