#if os(macOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct CoverHeroCard: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let coverID: String?
    var isRound = false
    var mosaicIDs: [String] = []
    let covers: CoverArtCache
    var openTitle: (() -> Void)?
    var openSubtitle: (() -> Void)?

    var body: some View {
        HStack(spacing: Spacing.xl) {
            artwork
                .frame(width: Self.coverSide, height: Self.coverSide)
                .elevation(.tile)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: eyebrow)
                    .font(.callout.weight(.semibold))
                    .opacity(Emphasis.secondaryOnArtwork)
                link(title, open: openTitle)
                    .font(.title.weight(.bold))
                    .lineLimit(2)
                if !subtitle.isEmpty {
                    link(subtitle, open: openSubtitle)
                        .font(.title3.weight(.medium))
                        .opacity(Emphasis.secondaryOnArtwork)
                        .lineLimit(1)
                }
            }
            .padding(.trailing, Self.playInset)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Palette.accent
                GeometryReader { proxy in
                    let side = max(proxy.size.width, proxy.size.height)
                    CoverView(id: coverID, size: .grid, covers: covers)
                        .frame(width: side, height: side)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .blur(radius: Self.backdropBlur)
                Color.black.opacity(Self.scrimOpacity)
            }
        }
        .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
        .elevation(.tile)
        .contentShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func link(_ text: String, open: (() -> Void)?) -> some View {
        if let open {
            Button(action: open) {
                Text(verbatim: text)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plainLink)
        } else {
            Text(verbatim: text)
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if isRound {
            ArtistImage(id: coverID, size: .grid, covers: covers)
        } else if !mosaicIDs.isEmpty {
            PlaylistArtwork(coverIDs: mosaicIDs, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
        } else {
            CoverView(id: coverID, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
        }
    }

    private static let playInset: CGFloat = CoverPlayButton.large + Spacing.xl * 2
    private static let coverSide: CGFloat = 148
    private static let backdropBlur: CGFloat = 60
    private static let scrimOpacity = 0.3
}
#endif
