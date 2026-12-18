#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct FavoritesSpotlight: View {
    let session: AppModel.Session
    let favorites: FavoritesArrangement
    let isPlaceholder: Bool
    let isCompact: Bool
    let margin: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if isPlaceholder {
            band
        } else if !favorites.rows.isEmpty {
            NavigationLink(value: MobileRoute.smartList(.favorites)) {
                band
            }
            .buttonStyle(SpotlightPressStyle())
            .accessibilityLabel(Text("Favorites"))
            .accessibilityValue(Text(verbatim: accessibilitySummary))
            .accessibilityAction(named: Text("Shuffle")) { shuffle() }
            .accessibilityAction(named: Text("Play")) { session.playback.playInOrder(trackIDs) }
            .overlay(alignment: .bottomTrailing) {
                shuffleButton
            }
            .contextMenu {
                Button("Play", systemImage: "play") { session.playback.playInOrder(trackIDs) }
                Button("Shuffle", systemImage: "shuffle") { shuffle() }
            }
        }
    }

    // MARK: Band

    private var band: some View {
        Group {
            if isCompact {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    header
                    deck
                    footer
                }
            } else {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    HStack(alignment: .center, spacing: Spacing.xxl) {
                        header
                            .frame(maxWidth: .infinity, alignment: .leading)
                        deck
                    }
                    footer
                }
            }
        }
        .padding(.horizontal, margin)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Self.bottomInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { backdrop }
        .environment(\.colorScheme, isPlaceholder ? colorScheme : .dark)
        .foregroundStyle(.primary)
        .contentShape(.rect)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "heart.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: Self.badgeSide, height: Self.badgeSide)
                    .background(Palette.favorite, in: .circle)
                    .symbolEffect(.bounce, value: favorites.rows.count)
                Text("Favorites")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(Self.eyebrowTracking)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, Spacing.xxs)
            Text("Songs You Love")
                .font(.title.weight(.bold))
                .tracking(Self.titleTracking)
                .lineLimit(2)
                .minimumScaleFactor(Self.titleMinimumScale)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: summary)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
        }
    }

    private var deck: some View {
        FavoritesDeck(
            cards: deckCards,
            covers: session.covers,
            side: isCompact ? Self.compactCard : Self.regularCard,
            showsGlow: !isPlaceholder
        )
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(alignment: .bottom, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Recently Favorited")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, Spacing.xxs)
                Text(verbatim: latestTitle)
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: latestArtist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Color.clear
                .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
        }
    }

    private var shuffleButton: some View {
        Button { shuffle() } label: {
            Image(systemName: "shuffle")
                .font(.system(size: ContinueListeningCard.playGlyph, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                .glassEffect(.regular.tint(.white.opacity(ContinueListeningCard.playTint)).interactive(), in: .circle)
                .padding(.trailing, margin)
                .padding(.bottom, Self.bottomInset)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var backdrop: some View {
        if isPlaceholder {
            Color(.secondarySystemBackground)
        } else {
            ZStack {
                LinearGradient(
                    colors: [FavoritesBackdrop.night, FavoritesBackdrop.plum],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [Palette.favorite.opacity(Self.glow), .clear],
                    center: .bottomTrailing, startRadius: 0, endRadius: Self.glowRadius
                )
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: Data

    private var trackIDs: [String] { favorites.rows.map(\.id) }

    private func shuffle() {
        session.playback.playShuffled(trackIDs)
    }

    private var deckCards: [FavoritesDeck.Card] {
        if isPlaceholder {
            return (0..<Self.placeholderCards).map { FavoritesDeck.Card(id: "placeholder-\($0)", coverID: nil) }
        }
        return favorites.coverIDs.prefix(Self.deckLimit).map { FavoritesDeck.Card(id: $0, coverID: $0) }
    }

    private var summary: String {
        guard !isPlaceholder else { return Self.placeholderSummary }
        return [
            Formats.count(favorites.rows.count, one: String(localized: "song"), many: String(localized: "songs")),
            Formats.totalDuration(seconds: favorites.duration)
        ].joined(separator: " · ")
    }

    private var latestTitle: String {
        guard !isPlaceholder, let row = favorites.rows.first else { return Self.placeholderTitle }
        return row.title
    }

    private var latestArtist: String {
        guard !isPlaceholder, let row = favorites.rows.first else { return Self.placeholderArtist }
        return row.artist.isEmpty ? String(localized: "Unknown Artist") : row.artist
    }

    private var accessibilitySummary: String {
        [summary, String(localized: "Recently Favorited"), latestTitle, latestArtist].joined(separator: ", ")
    }

    private static let bottomInset: CGFloat = Spacing.xl
    private static let badgeSide: CGFloat = 20
    private static let eyebrowTracking: CGFloat = 0.4
    private static let titleTracking: CGFloat = -0.5
    private static let titleMinimumScale: CGFloat = 0.8
    private static let compactCard: CGFloat = 132
    private static let regularCard: CGFloat = 176
    private static let deckLimit = 5
    private static let placeholderCards = 3
    private static let glow = 0.4
    private static let glowRadius: CGFloat = 420
    private static let placeholderSummary = "24 songs · 1 hour"
    private static let placeholderTitle = "Song Title"
    private static let placeholderArtist = "Artist Name"
}

// MARK: - Deck

private struct FavoritesDeck: View {
    struct Card: Identifiable, Hashable {
        let id: String
        let coverID: String?
    }

    let cards: [Card]
    let covers: CoverArtCache
    let side: CGFloat
    let showsGlow: Bool

    @Environment(\.isSpotlightPressed) private var isPressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                let pose = FanPose(index: index, count: cards.count, side: side)
                cover(card.coverID)
                    .elevation(index == 0 ? .artwork : .tile)
                    .zIndex(pose.depth)
                    .scrollTransition(transition, axis: .vertical) { content, phase in
                        let openness = 1 - abs(phase.value) * DeckMotion.closedShare
                        return content
                            .rotationEffect(.degrees(pose.angle * openness), anchor: .bottom)
                            .offset(x: pose.x * openness, y: pose.y * openness)
                    }
            }
        }
        .frame(height: side * Self.heightShare, alignment: .top)
        .background {
            if showsGlow, let front = cards.first?.coverID {
                CoverView(id: front, size: .grid, covers: covers)
                    .frame(width: side * Self.glowScale, height: side * Self.glowScale)
                    .blur(radius: Self.glowBlur)
                    .opacity(Self.glowOpacity)
            }
        }
        .scrollTransition(transition, axis: .vertical) { content, phase in
            content.rotation3DEffect(
                .degrees(phase.value * DeckMotion.tilt), axis: (x: 1, y: 0, z: 0), perspective: DeckMotion.perspective
            )
        }
        .scaleEffect(isPressed ? Self.pressedScale : 1)
        .animation(Motion.quick, value: isPressed)
        .animation(reduceMotion ? nil : Motion.notice, value: cards)
        .accessibilityHidden(true)
    }

    private var transition: ScrollTransitionConfiguration {
        reduceMotion ? .identity : .interactive.threshold(.visible(Self.visibleThreshold))
    }

    private func cover(_ id: String?) -> some View {
        CoverView(id: id, size: .grid, covers: covers)
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous)
                    .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
            }
    }

    private static let heightShare: CGFloat = 1.35
    private static let visibleThreshold = 0.9
    private static let pressedScale: CGFloat = 0.96
    private static let glowScale: CGFloat = 1.5
    private static let glowBlur: CGFloat = 48
    private static let glowOpacity = 0.55
    private static let edgeOpacity = 0.14
}

private nonisolated enum DeckMotion {
    static let closedShare = 0.8
    static let tilt = 10.0
    static let perspective: CGFloat = 0.6
}

private nonisolated struct FanPose: Sendable {
    let angle: Double
    let x: CGFloat
    let y: CGFloat
    let depth: Double

    init(index: Int, count: Int, side: CGFloat) {
        let slots = (0..<count).map(Self.slot)
        let center = (slots.max() ?? 0) + (slots.min() ?? 0)
        let slot = Self.slot(index) - center / 2
        angle = slot * Self.angleStep
        x = side * Self.spreadShare * slot
        y = side * Self.dropShare * slot * slot
        depth = -abs(slot) - Double(index) * Self.depthTieBreak
    }

    private static func slot(_ index: Int) -> Double {
        index.isMultiple(of: 2) ? -Double(index / 2) : Double((index + 1) / 2)
    }

    private static let angleStep = 7.0
    private static let spreadShare = 0.34
    private static let dropShare = 0.05
    private static let depthTieBreak = 0.01
}

private struct SpotlightPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isSpotlightPressed, configuration.isPressed)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var isSpotlightPressed = false
}
#endif
