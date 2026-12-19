#if os(macOS)
import SwiftUI
import Tokens

struct ToolbarMarquee: View {
    let text: String
    let font: Font
    let isEnabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            if isEnabled && !reduceMotion && textWidth > proxy.size.width && proxy.size.width > 0 {
                ScrollingToolbarTitle(text: text, font: font, textWidth: textWidth)
                    .id(text)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            } else {
                label.frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .background {
            label.fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
        }
        .clipped()
        .accessibilityLabel(Text(verbatim: text))
    }

    private var label: some View {
        Text(verbatim: text).font(font).lineLimit(1)
    }
}

private struct ScrollingToolbarTitle: View {
    let text: String
    let font: Font
    let textWidth: CGFloat

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var start = Date()

    private static let speed: CGFloat = 24
    private static let delay: TimeInterval = 1.4
    private static let gap = Spacing.xl

    var body: some View {
        let distance = textWidth + Self.gap
        let cycle = Self.delay + distance / Self.speed
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let phase = max(0, context.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: cycle)
            let offset = CGFloat(max(0, phase - Self.delay)) * Self.speed
            HStack(spacing: Self.gap) {
                label
                label
            }
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: layoutDirection == .leftToRight ? -offset : offset)
            .accessibilityHidden(true)
        }
    }

    private var label: some View {
        Text(verbatim: text).font(font).lineLimit(1)
    }
}
#endif
