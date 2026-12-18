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
    var stampDate: Date?
    let covers: CoverArtCache
    var openTitle: (() -> Void)?
    var openSubtitle: (() -> Void)?

    @State private var palette: ArtworkPalette?

    private var shownPalette: ArtworkPalette? {
        coverID == nil ? nil : palette ?? .neutral
    }

    private var isTinted: Bool { shownPalette != nil }

    var body: some View {
        HStack(spacing: Spacing.xl) {
            artwork
                .frame(width: Self.coverSide, height: Self.coverSide)
                .overlay {
                    if !isRound {
                        RoundedRectangle(cornerRadius: Self.coverRadius, style: .continuous)
                            .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
                    }
                }
                .shadow(color: .black.opacity(Self.coverShadowOpacity), radius: Self.coverShadowRadius, y: Self.coverShadowOffset)
                .overlay(alignment: .bottomTrailing) {
                    if let stampDate {
                        DayStamp(date: stampDate)
                            .offset(x: Self.stampOverhang, y: Self.stampOverhang)
                    }
                }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: eyebrow)
                    .font(.callout.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(Self.eyebrowTracking)
                    .foregroundStyle(isTinted ? AnyShapeStyle(.white.opacity(Self.eyebrowOpacity)) : AnyShapeStyle(.secondary))
                    .padding(.bottom, Spacing.xxs)
                link(title, open: openTitle)
                    .font(.title.weight(.bold))
                    .tracking(Self.titleTracking)
                    .lineLimit(2)
                if !subtitle.isEmpty {
                    link(subtitle, open: openSubtitle)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(isTinted ? AnyShapeStyle(.white.opacity(Self.subtitleOpacity)) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
            }
            .padding(.trailing, Self.playInset)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isTinted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(Self.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let shownPalette {
                MeshGradient(width: 3, height: 3, points: Self.meshPoints, colors: shownPalette.colors)
                    .overlay {
                        LinearGradient(colors: [.white.opacity(Self.sheenOpacity), .clear], startPoint: .top, endPoint: .center)
                    }
            } else {
                Color(nsColor: .quaternarySystemFill)
            }
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(isTinted ? AnyShapeStyle(.white.opacity(Self.edgeOpacity)) : AnyShapeStyle(.primary.opacity(Self.edgeOpacity)), lineWidth: Stroke.hairline)
        }
        .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .environment(\.colorScheme, isTinted ? .dark : colorScheme)
        .animation(Motion.standard, value: palette)
        .task(id: coverID) {
            palette = nil
            guard let coverID, let image = try? await covers.image(id: coverID, size: .grid) else { return }
            let extracted = await ArtworkPalette.extract(from: image)
            guard !Task.isCancelled else { return }
            palette = extracted
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @Environment(\.colorScheme) private var colorScheme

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
                .clipShape(.rect(cornerRadius: Self.coverRadius, style: .continuous))
        } else {
            CoverView(id: coverID, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Self.coverRadius, style: .continuous))
        }
    }

    static let inset: CGFloat = Spacing.l
    static let playTrailing: CGFloat = Spacing.xl
    static let playTint = 0.85
    private static let playInset: CGFloat = CoverPlayButton.large + playTrailing * 2
    private static let coverSide: CGFloat = 148
    private static let coverRadius: CGFloat = Radius.artwork
    private static let cornerRadius: CGFloat = coverRadius + inset
    private static let meshPoints: [SIMD2<Float>] = [
        [0, 0], [0.5, 0], [1, 0],
        [0, 0.5], [0.6, 0.45], [1, 0.5],
        [0, 1], [0.5, 1], [1, 1],
    ]
    private static let sheenOpacity = 0.1
    private static let eyebrowOpacity = 0.65
    private static let subtitleOpacity = 0.75
    private static let edgeOpacity = 0.12
    private static let eyebrowTracking: CGFloat = 0.4
    private static let titleTracking: CGFloat = -0.3
    private static let coverShadowOpacity = 0.35
    private static let coverShadowRadius: CGFloat = 12
    private static let coverShadowOffset: CGFloat = 6
    private static let stampOverhang: CGFloat = Spacing.s
}
#endif
