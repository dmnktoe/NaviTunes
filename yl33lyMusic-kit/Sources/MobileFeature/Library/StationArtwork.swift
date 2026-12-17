#if os(iOS)
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct StationArtwork: View {
    let station: InternetRadioStation?

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Rectangle().fill(.white)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                monogram
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: station?.homePageURL) {
            guard let station else {
                image = nil
                return
            }
            image = StationIcons.shared.cachedImage(for: station)
            if image == nil {
                image = await StationIcons.shared.image(for: station)
            }
        }
    }

    private var monogram: some View {
        Rectangle().fill(.tint.quinary)
            .overlay {
                GeometryReader { proxy in
                    Group {
                        if let initials = station.flatMap({ Self.initials(of: $0.name) }) {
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
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }

    static func initials(of name: String) -> String? {
        let letters = name
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap(\.first)
        guard !letters.isEmpty else { return nil }
        return String(letters).uppercased()
    }

    private static let initialsScale: CGFloat = 0.36
    private static let initialsTracking: CGFloat = 0.01
    private static let symbolScale: CGFloat = 0.36
}

struct LiveLevelIndicator: View {
    let isAnimating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paused = !isAnimating || reduceMotion
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: paused)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let count = Self.speeds.count
                let gap = size.width * Self.gapShare
                let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for index in 0..<count {
                    let level = paused
                        ? Self.restingLevels[index]
                        : Self.floor + (1 - Self.floor) * abs(sin(time * Self.speeds[index] + Self.phases[index]))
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

    private static let frameInterval: TimeInterval = 1.0 / 24
    private static let speeds: [Double] = [5.1, 3.7, 6.3, 4.4]
    private static let phases: [Double] = [0, 1.3, 2.1, 0.7]
    private static let restingLevels: [CGFloat] = [0.35, 0.6, 0.45, 0.3]
    private static let floor: CGFloat = 0.2
    private static let gapShare: CGFloat = 0.14
}

struct LiveBadge: View {
    let radio: RadioPlayer

    var body: some View {
        HStack(spacing: Spacing.xs + Spacing.xxs) {
            LiveLevelIndicator(isAnimating: radio.status == .playing)
                .frame(width: Self.indicatorWidth, height: Self.indicatorHeight)
            Text(radio.statusText)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(Self.tracking)
                .contentTransition(.opacity)
        }
        .foregroundStyle(.tint)
        .animation(Motion.quick, value: radio.status)
    }

    private static let indicatorWidth: CGFloat = 14
    private static let indicatorHeight: CGFloat = 11
    private static let tracking: CGFloat = 0.6
}
#endif
