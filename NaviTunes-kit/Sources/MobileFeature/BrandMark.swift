#if os(iOS)
import SwiftUI

struct BrandMark: View {
    private let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    init(size: CGFloat) {
        self.size = size
    }

    var body: some View {
        let inner = size * Self.innerShare
        ZStack {
            RoundedRectangle(cornerRadius: size * Self.outerCornerShare, style: .continuous)
                .fill(Self.outerColor)
                .scaleEffect(isRevealed ? 1 : Self.innerShare)
            RoundedRectangle(cornerRadius: inner * Self.innerCornerShare, style: .continuous)
                .fill(LinearGradient(colors: Self.innerColors, startPoint: .top, endPoint: .bottom))
                .frame(width: inner, height: inner)
            bars(side: inner)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            guard !isRevealed else { return }
            if reduceMotion {
                isRevealed = true
            } else {
                withAnimation(.spring(duration: 0.9, bounce: 0.25).delay(0.15)) { isRevealed = true }
            }
        }
    }

    private func bars(side: CGFloat) -> some View {
        HStack(spacing: side * Self.barSpacingShare) {
            ForEach(Array(Self.barShares.enumerated()), id: \.offset) { index, share in
                Capsule()
                    .fill(Color.white)
                    .frame(width: side * Self.barWidthShare, height: side * share * (isRevealed ? 1 : 0.32))
                    .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.35).delay(0.3 + Double(index) * 0.06), value: isRevealed)
            }
        }
    }

    private static let innerShare: CGFloat = 600 / 780
    private static let outerCornerShare: CGFloat = 223 / 780
    private static let innerCornerShare: CGFloat = 120 / 540
    private static let barWidthShare: CGFloat = 0.089
    private static let barSpacingShare: CGFloat = 0.065
    private static let barShares: [CGFloat] = [0.284, 0.556, 0.71, 0.444, 0.225]
    private static let outerColor = Color(red: 0.12, green: 0.62, blue: 0.62).opacity(0.3)
    private static let innerColors = [
        Color(red: 0.18, green: 0.8, blue: 0.75),
        Color(red: 0.04, green: 0.53, blue: 0.55)
    ]
}
#endif
