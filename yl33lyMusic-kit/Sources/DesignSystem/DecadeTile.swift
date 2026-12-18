import LibraryStore
import SwiftUI
import Tokens

public struct DecadeTile: View {
    let title: String
    let detail: String
    let startYear: Int
    let coverIDs: [String]
    let covers: CoverArtCache

    public init(title: String, detail: String, startYear: Int, coverIDs: [String], covers: CoverArtCache) {
        self.title = title
        self.detail = detail
        self.startYear = startYear
        self.coverIDs = coverIDs
        self.covers = covers
    }

    @Environment(\.redactionReasons) private var redactionReasons

    private var isRedacted: Bool { !redactionReasons.isEmpty }

    public var body: some View {
        artwork
            .overlay {
                if !isRedacted { shade }
            }
            .overlay(alignment: .bottom) { caption }
            .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous)
                    .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
            }
            .elevation(.tile)
            .contentShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var artwork: some View {
        if isRedacted {
            CoverView(id: nil, size: .grid, covers: covers)
        } else {
            CoverView(id: coverIDs.first, size: .grid, covers: covers)
                .grayscale(1)
                .contrast(Self.coverContrast)
                .colorMultiply(Self.tint(for: startYear).mix(with: .white, by: Self.tintLift))
        }
    }

    private var shade: some View {
        LinearGradient(
            stops: [
                .init(color: tint.opacity(0), location: Self.shadeStart),
                .init(color: tint.opacity(Self.tintStrength), location: Self.shadeMiddle),
                .init(color: .black.opacity(Self.floorStrength), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var caption: some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title)
                    .font(Self.titleFont)
                    .tracking(Self.titleTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.titleMinimumScale)
                Text(verbatim: detail)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isRedacted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white.opacity(Emphasis.secondaryOnArtwork)))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "shuffle")
                .font(.system(size: Self.shuffleGlyph, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Self.shuffleSide, height: Self.shuffleSide)
                .glassEffect(CoverPlayButton.glass, in: .circle)
                .opacity(isRedacted ? 0 : 1)
        }
        .foregroundStyle(isRedacted ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
        .padding(Spacing.m)
    }

    private var tint: Color { Self.tint(for: startYear) }

    public static func tint(for startYear: Int) -> Color {
        switch startYear {
        case 1980: .pink
        case 1990: .teal
        case 2000: .orange
        case 2010: .indigo
        case 2020: .mint
        default: .gray
        }
    }

    #if os(macOS)
    private static let titleFont = Font.system(size: 34, weight: .heavy)
    #else
    private static let titleFont = Font.system(.largeTitle, weight: .heavy)
    #endif

    private static let titleTracking: CGFloat = -1
    private static let titleMinimumScale: CGFloat = 0.6
    private static let shuffleSide: CGFloat = 32
    private static let shuffleGlyph: CGFloat = 13
    private static let coverContrast = 0.9
    private static let tintLift = 0.15
    private static let shadeStart = 0.35
    private static let shadeMiddle = 0.7
    private static let tintStrength = 0.35
    private static let floorStrength = 0.6
    private static let edgeOpacity = 0.12
}
