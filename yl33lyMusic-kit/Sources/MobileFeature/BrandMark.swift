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
        Image("BrandIcon")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .scaleEffect(isRevealed ? 1 : Self.hiddenScale)
            .opacity(isRevealed ? 1 : 0)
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

    private static let hiddenScale: CGFloat = 0.8
}
#endif
