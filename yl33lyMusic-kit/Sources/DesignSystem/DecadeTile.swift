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
        background
            .overlay {
                if !isRedacted {
                    GeometryReader { proxy in
                        CoverView(id: coverIDs.first, size: .grid, covers: covers)
                            .frame(width: proxy.size.width, height: proxy.size.width)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .opacity(Self.imageStrength)
                            .blendMode(.luminosity)
                    }
                }
            }
            .compositingGroup()
            .overlay {
                if !isRedacted {
                    LinearGradient(colors: [.clear, .black.opacity(Self.shade)], startPoint: .center, endPoint: .bottom)
                }
            }
            .overlay(alignment: .bottomLeading) { caption }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "shuffle")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                    .padding(Spacing.m)
                    .opacity(isRedacted ? 0 : 1)
            }
            .aspectRatio(Self.aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .contentShape(.rect(cornerRadius: Radius.tile))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var background: some View {
        if isRedacted {
            Rectangle().fill(.quaternary)
        } else {
            tint
        }
    }

    private var caption: some View {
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
    private static let titleFont = Font.system(size: 30, weight: .heavy)
    #else
    private static let titleFont = Font.system(.title, weight: .heavy)
    #endif

    private static let aspect: CGFloat = 1.5
    private static let imageStrength = 0.28
    private static let shade = 0.35
    private static let titleTracking: CGFloat = -0.5
    private static let titleMinimumScale: CGFloat = 0.6
}
