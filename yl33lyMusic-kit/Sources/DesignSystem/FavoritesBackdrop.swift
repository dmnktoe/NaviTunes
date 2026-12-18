import LibraryStore
import SwiftUI
import Tokens

public struct FavoritesBackdrop: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let stretch: CGFloat

    public init(coverIDs: [String], covers: CoverArtCache, stretch: CGFloat = 0) {
        self.coverIDs = coverIDs
        self.covers = covers
        self.stretch = stretch
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Self.night.frame(height: stretch)
                LinearGradient(colors: [Self.night, Self.plum], startPoint: .top, endPoint: .bottom)
            }
            Color.clear
                .overlay { marquee }
                .visualEffect { [stretch] content, proxy in
                    let pull = min(max(proxy.frame(in: .global).minY + stretch, 0), stretch)
                    return content.offset(y: -pull / 2)
                }
                .opacity(Self.marqueeOpacity)
            RadialGradient(
                colors: [Palette.favorite.opacity(Self.glow), .clear],
                center: .bottom, startRadius: 0, endRadius: Self.glowRadius
            )
            VStack(spacing: 0) {
                Self.night.opacity(Self.topShade).frame(height: stretch)
                LinearGradient(
                    stops: [
                        .init(color: Self.night.opacity(Self.topShade), location: 0),
                        .init(color: .clear, location: 0.3),
                        .init(color: Self.plum.opacity(Self.bottomShade), location: 0.62),
                        .init(color: Self.plum, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private var marquee: some View {
        VStack(spacing: Spacing.m) {
            CoverMarquee(coverIDs: coverIDs, covers: covers, speed: Self.speed)
            CoverMarquee(coverIDs: coverIDs.reversed(), covers: covers, speed: -Self.speed)
            CoverMarquee(
                coverIDs: Array(coverIDs.dropFirst(coverIDs.count / 2) + coverIDs.prefix(coverIDs.count / 2)),
                covers: covers, speed: Self.speed * Self.thirdRowShare
            )
        }
        .rotationEffect(.degrees(Self.tilt))
        .scaleEffect(Self.marqueeScale)
        .offset(y: stretch / 2)
    }

    public static let night = Color(red: 0.06, green: 0.02, blue: 0.06)
    public static let plum = Color(red: 0.24, green: 0.03, blue: 0.15)

    private static let speed: CGFloat = 18
    private static let thirdRowShare: CGFloat = 0.7
    private static let tilt: Double = -10
    private static let marqueeScale: CGFloat = 1.25
    private static let marqueeOpacity = 0.6
    private static let glow = 0.55
    private static let glowRadius: CGFloat = 360
    private static let topShade = 0.55
    private static let bottomShade = 0.85
}

public struct CoverMarquee: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let speed: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.holdsArtworkStill) private var holdsStill

    public init(coverIDs: [String], covers: CoverArtCache, speed: CGFloat) {
        self.coverIDs = coverIDs
        self.covers = covers
        self.speed = speed
    }

    public var body: some View {
        let tiles = repeated
        let cycle = CGFloat(tiles.count) * (Self.tileSide + Spacing.m)
        TimelineView(.animation(paused: reduceMotion || holdsStill || tiles.isEmpty)) { context in
            let travel = CGFloat(context.date.timeIntervalSinceReferenceDate) * speed
            let remainder = travel.truncatingRemainder(dividingBy: max(cycle, 1))
            let phase = remainder < 0 ? remainder + cycle : remainder
            Color.clear
                .overlay(alignment: .leading) {
                    HStack(spacing: Spacing.m) {
                        ForEach(Array((tiles + tiles + tiles).enumerated()), id: \.offset) { _, id in
                            CoverView(id: id, size: .grid, covers: covers)
                                .frame(width: Self.tileSide, height: Self.tileSide)
                                .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
                        }
                    }
                    .fixedSize()
                    .offset(x: phase - 2 * cycle)
                }
        }
        .frame(height: Self.tileSide)
        .frame(maxWidth: .infinity)
    }

    private var repeated: [String] {
        guard !coverIDs.isEmpty else { return [] }
        let copies = Int((Self.minimumTiles + coverIDs.count - 1) / coverIDs.count)
        return Array(repeating: coverIDs, count: max(copies, 1)).flatMap { $0 }
    }

    private static let tileSide: CGFloat = 108
    private static let minimumTiles = 8
}
