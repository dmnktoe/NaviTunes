import SwiftUI

extension View {
    public func skeletonShimmer(isActive: Bool = true) -> some View {
        modifier(SkeletonShimmer(isActive: isActive))
    }
}

struct SkeletonShimmer: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive {
            content.mask {
                if reduceMotion {
                    Color.black.opacity(Self.restingOpacity)
                } else {
                    TimelineView(.animation) { context in
                        let cycle = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: Self.period) / Self.period
                        GeometryReader { proxy in
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(Self.restingOpacity), location: Self.bandStart),
                                    .init(color: .black, location: 0.5),
                                    .init(color: .black.opacity(Self.restingOpacity), location: 1 - Self.bandStart)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: proxy.size.width * Self.sweep, height: proxy.size.height)
                            .offset(x: proxy.size.width * (cycle * (Self.sweep - 1) - (Self.sweep - 1)))
                        }
                    }
                }
            }
        } else {
            content
        }
    }

    private static let restingOpacity = 0.45
    private static let bandStart = 0.38
    private static let sweep: CGFloat = 3
    private static let period: TimeInterval = 1.6
}
