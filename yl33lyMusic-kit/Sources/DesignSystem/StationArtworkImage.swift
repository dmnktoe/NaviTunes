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
        Rectangle().fill(.fill.tertiary)
            .overlay {
                GeometryReader { proxy in
                    Group {
                        if let initials = name.flatMap(Self.initials(of:)) {
                            Text(initials)
                                .font(.system(size: proxy.size.width * Self.initialsScale, weight: .semibold, design: .rounded))
                                .tracking(-proxy.size.width * Self.initialsTracking)
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                        } else {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: proxy.size.width * Self.symbolScale, weight: .medium))
                        }
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }

    public static func initials(of name: String) -> String? {
        let letters = name
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap(\.first)
        guard !letters.isEmpty else { return nil }
        return String(letters).uppercased()
    }

    private static let backingInset: CGFloat = 1
    private static let initialsScale: CGFloat = 0.36
    private static let initialsTracking: CGFloat = 0.01
    private static let symbolScale: CGFloat = 0.36
}

public struct LiveLevelIndicator: View {
    let isAnimating: Bool

    public init(isAnimating: Bool) {
        self.isAnimating = isAnimating
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        let paused = !isAnimating || reduceMotion
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: paused)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let count = Self.speeds.count
                let gap = size.width * Self.gapShare
                let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for index in 0..<count {
                    let level = paused ? Self.restingLevels[index] : Self.level(of: index, at: time)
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

    private static func level(of index: Int, at time: TimeInterval) -> CGFloat {
        let slow = sin(time * speeds[index] + phases[index])
        let drift = sin(time * speeds[index] * driftRatio + phases[index] * 2)
        let wave = (slow * (1 - driftShare) + drift * driftShare + 1) / 2
        return floor + (1 - floor) * CGFloat(wave * wave * (3 - 2 * wave))
    }

    private static let frameInterval: TimeInterval = 1.0 / 60
    private static let speeds: [Double] = [2.3, 1.7, 2.7, 2.0]
    private static let phases: [Double] = [0, 1.3, 2.1, 0.7]
    private static let driftRatio = 0.43
    private static let driftShare = 0.35
    private static let restingLevels: [CGFloat] = [0.35, 0.6, 0.45, 0.3]
    private static let floor: CGFloat = 0.28
    private static let gapShare: CGFloat = 0.14
}
