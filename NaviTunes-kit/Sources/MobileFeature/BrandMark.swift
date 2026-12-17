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
        let side = size * Self.frontShare
        ZStack(alignment: .bottom) {
            tile(.back, side: side)
            tile(.middle, side: side)
            front(side: side)
        }
        .frame(width: size, height: size, alignment: .bottom)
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

    private func tile(_ layer: Layer, side: CGFloat) -> some View {
        let width = side * layer.widthShare
        let shape = RoundedRectangle(cornerRadius: width * Self.cornerShare, style: .continuous)
        return shape
            .fill(layer.color)
            .frame(width: width, height: side * 0.6)
            .padding(.bottom, side * 0.4)
            .offset(y: isRevealed ? -side * layer.riseShare : 0)
    }

    private func front(side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * Self.cornerShare, style: .continuous)
        return shape
            .fill(Layer.front.color)
            .overlay { bars(side: side) }
            .frame(width: side, height: side)
    }

    private func bars(side: CGFloat) -> some View {
        HStack(spacing: side * 0.053) {
            ForEach(Array(Self.barShares.enumerated()), id: \.offset) { index, share in
                Capsule()
                    .fill(Self.barColor)
                    .frame(width: side * 0.072, height: side * share * (isRevealed ? 1 : 0.32))
                    .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.35).delay(0.3 + Double(index) * 0.06), value: isRevealed)
            }
        }
    }

    private enum Layer {
        case front, middle, back

        var color: Color {
            switch self {
            case .front: Color(red: 0.02, green: 0.52, blue: 0.57)
            case .middle: Color(red: 0.06, green: 0.62, blue: 0.68)
            case .back: Color(red: 0.12, green: 0.72, blue: 0.76)
            }
        }

        var widthShare: CGFloat {
            switch self {
            case .front: 1
            case .middle: 0.844
            case .back: 0.696
            }
        }

        var riseShare: CGFloat {
            switch self {
            case .front: 0
            case .middle: 0.096
            case .back: 0.167
            }
        }
    }

    private static let frontShare: CGFloat = 0.857
    private static let cornerShare: CGFloat = 0.226
    private static let barShares: [CGFloat] = [0.231, 0.453, 0.578, 0.361, 0.183]
    private static let barColor = Color.white
}
#endif
