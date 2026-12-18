import LibraryStore
import SwiftUI
import Tokens

public struct ArtistSpotlightCard: View {
    let name: String
    let detail: String
    let coverID: String?
    let covers: CoverArtCache

    public init(name: String, detail: String, coverID: String?, covers: CoverArtCache) {
        self.name = name
        self.detail = detail
        self.coverID = coverID
        self.covers = covers
    }

    public var body: some View {
        Color.clear
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let side = max(proxy.size.width, proxy.size.height)
                    CoverView(id: coverID, size: .large, covers: covers)
                        .frame(width: side, height: side)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0), location: Self.scrimStart),
                        .init(color: .black.opacity(Self.scrimOpacity), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(verbatim: name)
                        .font(.title2.weight(.bold))
                        .tracking(-0.4)
                        .lineLimit(2)
                        .minimumScaleFactor(Self.titleMinimumScale)
                    Text(verbatim: detail)
                        .font(.subheadline.weight(.medium))
                        .opacity(Emphasis.secondaryOnArtwork)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.leading, Spacing.l)
                .padding(.bottom, Spacing.l)
                .padding(.trailing, Self.titleTrailingInset)
            }
            .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
            .elevation(.tile)
            .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }

    private static let aspectRatio: CGFloat = 4 / 5
    private static let cornerRadius: CGFloat = 22
    private static let scrimStart = 0.45
    private static let scrimOpacity = 0.7
    private static let titleMinimumScale: CGFloat = 0.7
    private static let titleTrailingInset: CGFloat = 72
}
