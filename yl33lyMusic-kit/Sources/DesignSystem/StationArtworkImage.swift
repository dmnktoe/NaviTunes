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
                let count = Self.periods.count
                let gap = size.width * Self.gapShare
                let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for index in 0..<count {
                    let level = Self.envelope[index] * (paused ? Self.restingLevel : Self.level(index, at: time))
                    let height = max(size.height * level, width)
                    let rect = CGRect(
                        x: CGFloat(index) * (width + gap), y: (size.height - height) / 2,
                        width: width, height: height
                    )
                    canvas.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .foreground)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func level(_ index: Int, at time: TimeInterval) -> CGFloat {
        let beat = time / periods[index] + offsets[index]
        let step = beat.rounded(.down)
        let progress = beat - step
        let eased = progress * progress * (3 - 2 * progress)
        let from = target(index, step: Int(step))
        let to = target(index, step: Int(step) + 1)
        return from + (to - from) * CGFloat(eased)
    }

    private static func target(_ index: Int, step: Int) -> CGFloat {
        var hash = UInt64(bitPattern: Int64(step)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(index + 1) &* 0xBF58_476D_1CE4_E5B9
        hash ^= hash >> 31
        hash = hash &* 0x94D0_49BB_1331_11EB
        hash ^= hash >> 29
        let unit = CGFloat(hash % 10_000) / 10_000
        return floor + (1 - floor) * unit
    }

    private static let envelope: [CGFloat] = [0.45, 0.75, 1, 0.75, 0.45]
    private static let periods: [Double] = [0.29, 0.23, 0.26, 0.21, 0.31]
    private static let offsets: [Double] = [0, 0.53, 0.17, 0.71, 0.37]
    private static let restingLevel: CGFloat = 0.7
    private static let floor: CGFloat = 0.35
    private static let gapShare: CGFloat = 0.11
}
