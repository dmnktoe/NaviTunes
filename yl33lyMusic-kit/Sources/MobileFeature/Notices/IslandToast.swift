#if os(iOS)
import DesignSystem
import SwiftUI
import Tokens
import UIKit
import yl33lyMusicCore

struct IslandToastHost: View {
    let center: NoticeCenter
    let hitArea: NoticeHitArea

    @State private var shown: NoticeCenter.Entry?
    @State private var isExpanded = false
    @State private var isCollapsing = false
    @State private var isDragging = false
    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { safe in
            GeometryReader { proxy in
                let island = IslandGeometry(size: proxy.size, safeTop: safe.safeAreaInsets.top)
                ZStack(alignment: .top) {
                    if let shown {
                        toast(shown.notice, island: island)
                            .id(shown.id)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hitArea.frame = $0 }
                            .onDisappear { hitArea.frame = .null }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .ignoresSafeArea()
        }
        .onChange(of: center.current, initial: true) { _, entry in update(to: entry) }
        .onChange(of: voiceOver, initial: true) { center.readingScale = voiceOver ? Self.voiceOverReading : 1 }
        .sensoryFeedback(trigger: shown?.id) { _, id in
            guard id != nil, let notice = shown?.notice else { return nil }
            return notice.severity.feedback
        }
    }

    // MARK: - Toast

    private func toast(_ notice: Notice, island: IslandGeometry) -> some View {
        let morphs = island.hasIsland && !reduceMotion
        let open = isExpanded || !morphs
        let shape = island.hasIsland
            ? AnyShape(RoundedRectangle(cornerRadius: Self.islandRadius, style: .continuous))
            : AnyShape(ConcentricRectangle(corners: .concentric(minimum: .fixed(island.cutout.height / 2)), isUniform: true))
        return NoticeLabel(
            systemImage: notice.systemImage, title: notice.title, message: notice.message,
            tint: notice.severity.tint, actionTitle: notice.action?.title
        ) {
            if let action = notice.action { center.perform(action) }
        }
        .padding(.horizontal, island.hasIsland ? Spacing.xl : Spacing.l)
        .padding(.top, island.hasIsland ? IslandGeometry.band + Spacing.s : Spacing.m)
        .padding(.bottom, island.hasIsland ? Spacing.xl : Spacing.m)
        .frame(width: island.toastWidth)
        .opacity(isExpanded ? 1 : 0)
        .blur(radius: isExpanded || reduceMotion ? 0 : Self.entryBlur)
        .scaleEffect(isExpanded || reduceMotion ? 1 : Self.entryScale, anchor: .top)
        .frame(
            width: open ? island.toastWidth : island.cutout.width,
            height: open ? nil : island.cutout.height,
            alignment: .top
        )
        .background {
            if island.hasIsland { shape.fill(.black) }
        }
        .clipShape(shape)
        .glassEffect(island.hasIsland ? .regular.tint(.black) : .regular, in: shape)
        .environment(\.colorScheme, island.hasIsland ? .dark : colorScheme)
        .opacity(reduceMotion && !isExpanded ? 0 : 1)
        .offset(y: offset(island: island, morphs: morphs))
        .contentShape(shape)
        .gesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Dismiss")) { center.dismiss() }
        .accessibilityAction(.escape) { center.dismiss() }
    }

    private func offset(island: IslandGeometry, morphs: Bool) -> CGFloat {
        if island.hasIsland { return (morphs && !isExpanded ? island.cutout.minY : IslandGeometry.top) + drag }
        if reduceMotion { return island.restingTop + drag }
        return (isExpanded ? island.restingTop : -Self.offscreen) + drag
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: Spacing.xs)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    center.hold()
                }
                let dy = value.translation.height
                drag = dy < 0 ? dy : dy * Self.pullResistance
            }
            .onEnded { value in
                isDragging = false
                center.release()
                let flung = value.translation.height < -Self.dismissDistance
                    || value.predictedEndTranslation.height < -Self.flingDistance
                if flung { center.dismiss() }
                withAnimation(Motion.notice) { drag = 0 }
            }
    }

    // MARK: - Presentation

    private func update(to entry: NoticeCenter.Entry?) {
        guard !isCollapsing else { return }
        switch (shown, entry) {
        case (nil, let entry?):
            present(entry)
        case (let old?, let entry?) where old.id == entry.id:
            withAnimation(Motion.quick) { shown = entry }
            if old.notice != entry.notice { announce(entry.notice) }
        case (.some, _):
            collapse()
        case (nil, nil):
            break
        }
    }

    private func present(_ entry: NoticeCenter.Entry) {
        shown = entry
        isExpanded = false
        drag = 0
        announce(entry.notice)
        Task { @MainActor in
            withAnimation(reduceMotion ? Self.fade : Motion.notice) { isExpanded = true }
        }
    }

    private func collapse() {
        isCollapsing = true
        withAnimation(reduceMotion ? Self.fade : Self.retreat) {
            isExpanded = false
        } completion: {
            isCollapsing = false
            shown = nil
            if let next = center.current { present(next) }
        }
    }

    private func announce(_ notice: Notice) {
        var text = AttributedString("\(notice.title). \(notice.message)")
        text.accessibilitySpeechAnnouncementPriority = notice.severity == .error ? .high : .default
        AccessibilityNotification.Announcement(text).post()
    }

    private static let islandRadius: CGFloat = 32
    private static let entryBlur: CGFloat = 8
    private static let entryScale: CGFloat = 0.86
    private static let offscreen: CGFloat = 220
    private static let pullResistance: CGFloat = 0.12
    private static let dismissDistance: CGFloat = 28
    private static let flingDistance: CGFloat = 90
    private static let voiceOverReading = 2.5
    private static let fade: Animation = .easeInOut(duration: 0.22)
    private static let retreat: Animation = .spring(response: 0.36, dampingFraction: 0.9)
}

private struct IslandGeometry {
    let hasIsland: Bool
    let cutout: CGRect
    let toastWidth: CGFloat
    let restingTop: CGFloat

    init(size: CGSize, safeTop: CGFloat) {
        let isPortrait = size.height > size.width
        hasIsland = UIDevice.current.userInterfaceIdiom == .phone && isPortrait && safeTop >= Self.islandSafeTop
        cutout = CGRect(
            x: (size.width - Self.pill.width) / 2, y: Self.pillCenter - Self.pill.height / 2,
            width: Self.pill.width, height: Self.pill.height
        )
        toastWidth = min(size.width - (hasIsland ? Spacing.m : Spacing.l) * 2, Self.maximumWidth)
        restingTop = max(safeTop, Spacing.l) + Spacing.xs
    }

    static let top: CGFloat = 11
    static let band: CGFloat = 40

    private static let islandSafeTop: CGFloat = 59
    private static let pill = CGSize(width: 88, height: 32)
    private static let pillCenter: CGFloat = 31
    private static let maximumWidth: CGFloat = 460
}

extension Notice.Severity {
    var tint: Color {
        switch self {
        case .info: Palette.accent
        case .success: Palette.success
        case .warning: Palette.warning
        case .error: Palette.error
        }
    }

    var feedback: SensoryFeedback {
        switch self {
        case .info: .impact(weight: .light)
        case .success: .success
        case .warning: .warning
        case .error: .error
        }
    }
}
#endif
