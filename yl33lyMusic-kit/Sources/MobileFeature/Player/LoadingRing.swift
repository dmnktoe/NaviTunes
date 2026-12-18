#if os(iOS)
import SwiftUI
import Tokens

struct SpinningArc: View {
    var isAnimating = true
    var lineWidth: CGFloat = 2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isAnimating)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            ZStack {
                Circle()
                    .stroke(.foreground.opacity(Self.trackOpacity), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: Self.arc)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360 - 90))
            }
            .padding(lineWidth / 2)
        }
        .accessibilityHidden(true)
    }

    private static let arc: CGFloat = 0.28
    private static let trackOpacity = 0.18
    private static let period: Double = 0.9
}

struct LoadingRing: View {
    let systemImage: String
    let isLoading: Bool
    var side: CGFloat = 30
    var glyph: CGFloat = 13
    var lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            SpinningArc(isAnimating: isLoading, lineWidth: lineWidth)
                .foregroundStyle(.tint)
                .opacity(isLoading ? 1 : 0)
            Image(systemName: systemImage)
                .font(.system(size: glyph, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: side, height: side)
        .animation(Motion.quick, value: isLoading)
    }
}
#endif
