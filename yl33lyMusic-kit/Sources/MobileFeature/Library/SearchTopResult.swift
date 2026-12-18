#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct SearchTopHit {
    let kind: String
    let title: String
    let subtitle: String
    let coverID: String?
    var isRound = false
    var isPlaying = false
    let open: () -> Void
    let play: () -> Void
}

struct SearchTopResult<Menu: View>: View {
    let hit: SearchTopHit
    let covers: CoverArtCache
    @ViewBuilder let menu: () -> Menu

    var body: some View {
        Button(action: hit.open) {
            SearchTopResultCard(hit: hit, covers: covers)
        }
        .buttonStyle(PressStyle())
        .overlay(alignment: .trailing) {
            Button(action: hit.play) {
                Image(systemName: hit.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: SearchTopResultCard.playGlyph, weight: .bold))
                    .foregroundStyle(hit.coverID == nil ? Color.white : Color.black)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                    .glassEffect(
                        .regular.tint(hit.coverID == nil ? Palette.accent : .white.opacity(SearchTopResultCard.playTint)).interactive(),
                        in: .circle
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hit.isPlaying ? Text("Pause") : Text("Play \(hit.title)"))
            .padding(.trailing, SearchTopResultCard.playTrailing)
        }
        .contextMenu { menu() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [hit.kind, hit.title, hit.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, hit.open)
        .accessibilityAction(named: hit.isPlaying ? Text("Pause") : Text("Play"), hit.play)
    }
}

private struct SearchTopResultCard: View {
    let hit: SearchTopHit
    let covers: CoverArtCache

    @State private var palette: ArtworkPalette?
    @Environment(\.colorScheme) private var colorScheme

    private var shownPalette: ArtworkPalette? {
        hit.coverID == nil ? nil : palette ?? .neutral
    }

    private var isTinted: Bool { shownPalette != nil }

    var body: some View {
        HStack(spacing: Spacing.l) {
            artwork
                .frame(width: Self.coverSide, height: Self.coverSide)
                .shadow(color: .black.opacity(Self.coverShadowOpacity), radius: Self.coverShadowRadius, y: Self.coverShadowOffset)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: hit.kind)
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(Self.eyebrowTracking)
                    .foregroundStyle(isTinted ? AnyShapeStyle(.white.opacity(Self.eyebrowOpacity)) : AnyShapeStyle(.secondary))
                    .padding(.bottom, Spacing.xxs)
                Text(verbatim: hit.title)
                    .font(.title2.weight(.bold))
                    .tracking(Self.titleTracking)
                    .lineLimit(2)
                    .minimumScaleFactor(Self.titleMinimumScale)
                if !hit.subtitle.isEmpty {
                    Text(verbatim: hit.subtitle)
                        .font(.subheadline.weight(.medium))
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
                Color(.secondarySystemBackground)
            }
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(
                    isTinted ? AnyShapeStyle(.white.opacity(Self.edgeOpacity)) : AnyShapeStyle(.primary.opacity(Self.edgeOpacity)),
                    lineWidth: Stroke.hairline
                )
        }
        .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .environment(\.colorScheme, isTinted ? .dark : colorScheme)
        .animation(Motion.standard, value: palette)
        .task(id: hit.coverID) {
            palette = nil
            guard let id = hit.coverID, let image = try? await covers.image(id: id, size: .grid) else { return }
            let extracted = await ArtworkPalette.extract(from: image)
            guard !Task.isCancelled else { return }
            palette = extracted
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if hit.isRound {
            ArtistImage(id: hit.coverID, size: .grid, covers: covers)
        } else {
            CoverView(id: hit.coverID, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Self.coverRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Self.coverRadius, style: .continuous)
                        .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
                }
        }
    }

    static let playTrailing: CGFloat = Spacing.l + Spacing.xs

    static let playGlyph: CGFloat = 18

    static let playTint = 0.85
    private static let inset: CGFloat = Spacing.m
    private static let playInset: CGFloat = CoverPlayButton.large + playTrailing
    private static let coverSide: CGFloat = 104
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
    private static let titleMinimumScale: CGFloat = 0.8
    private static let coverShadowOpacity = 0.35
    private static let coverShadowRadius: CGFloat = 12
    private static let coverShadowOffset: CGFloat = 6
}
#endif
