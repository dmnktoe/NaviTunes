#if os(macOS)
import DesignSystem
import SwiftUI
import Tokens
import yl33lyMusicCore

struct NoticeBanner: View {
    let center: NoticeCenter

    @State private var isHovering = false
    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        ZStack(alignment: .top) {
            if let entry = center.current {
                banner(entry.notice)
                    .id(entry.id)
                    .transition(transition)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.top, Spacing.s)
        .padding(.horizontal, Spacing.l)
        .animation(reduceMotion ? Self.fade : Motion.notice, value: center.current?.id)
        .animation(Motion.quick, value: center.current?.revision)
        .onChange(of: center.current?.id) { announce(center.current?.notice) }
        .onChange(of: voiceOver, initial: true) { center.readingScale = voiceOver ? Self.voiceOverReading : 1 }
    }

    private func banner(_ notice: Notice) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return NoticeLabel(
            systemImage: notice.systemImage, title: notice.title, message: notice.message,
            tint: notice.severity.tint, actionTitle: notice.action?.title,
            actionSystemImage: notice.action?.systemImage
        ) {
            if let action = notice.action { center.perform(action) }
        }
        .padding(.vertical, Spacing.m)
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.l)
        .frame(maxWidth: Self.maximumWidth)
        .glassEffect(.regular, in: shape)
        .overlay(alignment: .topLeading) {
            if isHovering {
                Button("Dismiss", systemImage: "xmark") { center.dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.caption2.weight(.bold))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.mini)
                    .offset(x: -Spacing.xs, y: -Spacing.xs)
                    .transition(.opacity)
            }
        }
        .offset(y: drag)
        .onHover { hovering in
            withAnimation(Motion.quick) { isHovering = hovering }
            hovering ? center.hold() : center.release()
        }
        .onDisappear {
            if isHovering { center.release() }
            isHovering = false
        }
        .gesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Dismiss")) { center.dismiss() }
    }

    private var transition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: Self.entryScale, anchor: .top)),
                removal: .move(edge: .top).combined(with: .opacity)
            )
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: Spacing.xs)
            .onChanged { value in
                let dy = value.translation.height
                drag = dy < 0 ? dy : dy * Self.pullResistance
            }
            .onEnded { value in
                if value.translation.height < -Self.dismissDistance { center.dismiss() }
                withAnimation(Motion.notice) { drag = 0 }
            }
    }

    private func announce(_ notice: Notice?) {
        guard let notice else { return }
        var text = AttributedString("\(notice.title). \(notice.message)")
        text.accessibilitySpeechAnnouncementPriority = notice.severity == .error ? .high : .default
        AccessibilityNotification.Announcement(text).post()
    }

    private static let radius: CGFloat = 20
    private static let maximumWidth: CGFloat = 480
    private static let entryScale: CGFloat = 0.94
    private static let pullResistance: CGFloat = 0.12
    private static let dismissDistance: CGFloat = 20
    private static let voiceOverReading = 2.5
    private static let fade: Animation = .easeInOut(duration: 0.22)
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
}
#endif
