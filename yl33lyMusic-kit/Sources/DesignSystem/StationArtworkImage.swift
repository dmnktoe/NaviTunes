import CoreGraphics
import SwiftUI

public struct StationArtworkImage: View {
    let name: String?
    let image: CGImage?

    public init(name: String?, image: CGImage?) {
        self.name = name
        self.image = image
    }

    public var body: some View {
        ZStack {
            if let image {
                Rectangle().fill(.white)
                    .padding(Self.backingInset)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                monogram
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var monogram: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                LinearGradient(colors: [.white.opacity(Self.sheen), .clear], startPoint: .top, endPoint: .bottom)
                    .blendMode(.plusLighter)
            }
            .overlay {
                GeometryReader { proxy in
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: proxy.size.width * Self.symbolScale, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }

    private static let backingInset: CGFloat = 1
    private static let symbolScale: CGFloat = 0.34
    private static let sheen = 0.12
}

public struct LiveLevelIndicator: View {
    let isAnimating: Bool

    public init(isAnimating: Bool) {
        self.isAnimating = isAnimating
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        let paused = !isAnimating || reduceMotion
        TimelineView(.animation(paused: paused)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let count = Self.slow.count
                let gap = size.width * Self.gapShare
                let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for index in 0..<count {
                    let level = paused ? Self.restingLevel : Self.level(index, at: time)
                    let height = max(size.height * level, width)
                    let rect = CGRect(
                        x: CGFloat(index) * (width + gap), y: size.height - height,
                        width: width, height: height
                    )
                    canvas.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .foreground)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func level(_ index: Int, at time: TimeInterval) -> CGFloat {
        let wave = Self.slowWeight * sin(time * slow[index] + phases[index])
            + (1 - Self.slowWeight) * sin(time * fast[index] + phases[index] * 2)
        let unit = (wave + 1) / 2
        return floor + (1 - floor) * CGFloat(unit * unit * (3 - 2 * unit))
    }

    private static let slow: [Double] = [2.3, 3.1, 1.9]
    private static let fast: [Double] = [5.2, 4.3, 6.1]
    private static let phases: [Double] = [0, 1.9, 3.4]
    private static let slowWeight = 0.7
    private static let restingLevel: CGFloat = 0.3
    private static let floor: CGFloat = 0.22
    private static let gapShare: CGFloat = 0.2
}
