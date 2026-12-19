#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct FavoritesBand: View {
    let session: AppModel.Session
    let favorites: FavoritesArrangement
    let isPlaceholder: Bool
    let open: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var playback: Playback { session.playback }

    var body: some View {
        if isPlaceholder {
            band
        } else if !favorites.rows.isEmpty {
            Button(action: open) {
                band
            }
            .buttonStyle(FavoritesBandButtonStyle())
            .pointerStyle(.link)
            .accessibilityLabel(Text("Favorites"))
            .accessibilityValue(Text(verbatim: accessibilitySummary))
            .accessibilityAction(named: Text("Shuffle")) { PagePlayback.shuffle(trackIDs, with: playback) }
            .accessibilityAction(named: Text("Play")) { PagePlayback.play(trackIDs, with: playback) }
            .overlay(alignment: .bottomTrailing) {
                shuffleButton
            }
            .symbolContextMenu {
                Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(trackIDs, with: playback) }
                Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(trackIDs, with: playback) }
                Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(trackIDs) }
                Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(trackIDs) }
            }
        }
    }

    // MARK: Band

    private var band: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(alignment: .center, spacing: Spacing.xxl) {
                header
                    .frame(maxWidth: .infinity, alignment: .leading)
                CoverDeck(cards: deckCards, covers: session.covers, side: Self.cardSide, showsGlow: !isPlaceholder)
            }
            footer
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Self.bottomInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { backdrop }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
        }
        .environment(\.colorScheme, isPlaceholder ? colorScheme : .dark)
        .foregroundStyle(.primary)
        .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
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
                    .font(.callout.weight(.bold))
                    .textCase(.uppercase)
                    .tracking(Self.eyebrowTracking)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, Spacing.xxs)
            Text("Songs You Love")
                .font(.largeTitle.weight(.bold))
                .tracking(Self.titleTracking)
                .lineLimit(2)
                .minimumScaleFactor(Self.titleMinimumScale)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: summary)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
        }
    }

    private var footer: some View {
        HStack(alignment: .bottom, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Recently Favorited")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, Spacing.xxs)
                Text(verbatim: latestTitle)
                    .font(.body.weight(.semibold))
                Text(verbatim: latestArtist)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Color.clear
                .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
        }
    }

    private var shuffleButton: some View {
        Button {
            PagePlayback.shuffle(trackIDs, with: playback)
        } label: {
            Image(systemName: "shuffle")
                .font(.system(size: Self.shuffleGlyph, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: CoverPlayButton.large, height: CoverPlayButton.large)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .glassEffect(.regular.tint(.white.opacity(CoverHeroCard.playTint)).interactive(), in: .circle)
        .padding(.trailing, Spacing.xl)
        .padding(.bottom, Self.bottomInset)
        .help(Text("Shuffle"))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var backdrop: some View {
        if isPlaceholder {
            Color(nsColor: .quaternarySystemFill)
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

    private var deckCards: [CoverDeck.Card] {
        if isPlaceholder {
            return (0..<Self.placeholderCards).map { CoverDeck.Card(id: "placeholder-\($0)", coverID: nil) }
        }
        return favorites.coverIDs.prefix(Self.deckLimit).map { CoverDeck.Card(id: $0, coverID: $0) }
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
    private static let cornerRadius: CGFloat = Radius.artwork + Spacing.l
    private static let badgeSide: CGFloat = 22
    private static let eyebrowTracking: CGFloat = 0.4
    private static let titleTracking: CGFloat = -0.5
    private static let titleMinimumScale: CGFloat = 0.8
    private static let cardSide: CGFloat = 176
    private static let shuffleGlyph: CGFloat = 20
    private static let deckLimit = 4
    private static let placeholderCards = 3
    private static let glow = 0.4
    private static let glowRadius: CGFloat = 520
    private static let edgeOpacity = 0.12
    private static let placeholderSummary = "24 songs · 1 hour"
    private static let placeholderTitle = "Song Title"
    private static let placeholderArtist = "Artist Name"
}
private struct FavoritesBandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.035 : 0)
    }
}
#endif
