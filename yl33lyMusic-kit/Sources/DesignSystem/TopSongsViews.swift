import LibraryStore
import SwiftUI
import Tokens

public struct PodiumTile: View {
    let rank: Int
    let coverID: String?
    let title: String
    let detail: String
    let covers: CoverArtCache
    let side: CGFloat

    public init(rank: Int, coverID: String?, title: String, detail: String, covers: CoverArtCache, side: CGFloat) {
        self.rank = rank
        self.coverID = coverID
        self.title = title
        self.detail = detail
        self.covers = covers
        self.side = side
    }

    public var body: some View {
        VStack(spacing: Spacing.s) {
            CoverView(id: coverID, size: rank == 1 ? .large : .grid, covers: covers)
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
                .elevation(rank == 1 ? .artwork : .tile)
                .overlay(alignment: .bottom) {
                    RankMedal(rank: rank)
                        .offset(y: RankMedal.size / 2)
                }
                .padding(.bottom, RankMedal.size / 2)
            VStack(spacing: 1) {
                Text(verbatim: title)
                    .font(.footnote.weight(.semibold))
                Text(verbatim: detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(width: side)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

public struct RankMedal: View {
    let rank: Int

    public init(rank: Int) {
        self.rank = rank
    }

    public var body: some View {
        Text(verbatim: rank.formatted())
            .font(.subheadline.weight(.heavy))
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: Self.size, height: Self.size)
            .glassEffect(.regular.tint(tint), in: .circle)
            .accessibilityHidden(true)
    }

    private var tint: Color {
        switch rank {
        case 1: Color(red: 0.93, green: 0.72, blue: 0.2)
        case 2: Color(red: 0.62, green: 0.66, blue: 0.72)
        default: Color(red: 0.76, green: 0.5, blue: 0.3)
        }
    }

    public static let size: CGFloat = 34
}

public struct PlayCountBadge: View {
    let count: Int

    public init(count: Int) {
        self.count = count
    }

    public var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "play.fill")
                .imageScale(.small)
            Text(verbatim: count.formatted())
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(.fill.tertiary, in: .capsule)
    }
}

public struct TopSongsGlow: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: Palette.accent.opacity(Self.glow), location: 0),
                .init(color: .orange.opacity(Self.glow * Self.midShare), location: 0.55),
                .init(color: .orange.opacity(0), location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
        .accessibilityHidden(true)
    }

    private static let glow = 0.38
    private static let midShare = 0.4
}
