#if os(iOS)
import DesignSystem
import SwiftUI

struct ArtworkBackground: View {
    let palette: ArtworkPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: reduceMotion)) { context in
            MeshGradient(width: 3, height: 3, points: points(at: context.date), colors: palette.colors)
        }
        .overlay(Color.black.opacity(Self.scrimOpacity))
        .animation(.easeInOut(duration: Self.colorDuration), value: palette)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func points(at date: Date) -> [SIMD2<Float>] {
        let time = reduceMotion ? 0 : Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period))
        let drift = Self.drift
        return [
            [0, 0], [0.5 + drift * sin(time * 0.13), 0], [1, 0],
            [0, 0.5 + drift * cos(time * 0.19)],
            [0.5 + 1.5 * drift * sin(time * 0.21), 0.5 + 1.5 * drift * cos(time * 0.17)],
            [1, 0.5 + drift * sin(time * 0.23)],
            [0, 1], [0.5 + drift * cos(time * 0.11), 1], [1, 1],
        ]
    }

    private static let frameInterval: TimeInterval = 1 / 30
    private static let period: TimeInterval = 3600
    private static let drift: Float = 0.08
    private static let scrimOpacity = 0.12
    private static let colorDuration: TimeInterval = 0.8
}
#endif
