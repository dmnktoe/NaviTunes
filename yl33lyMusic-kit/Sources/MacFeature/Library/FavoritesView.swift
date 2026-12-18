#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct FavoritesView: View {
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var arrangement = FavoritesArrangement()
    @State private var sort: TrackSort?
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsHeader = true

    private var playback: Playback { session.playback }
    private var ids: [String] { arrangement.rows.map(\.id) }

    var body: some View {
        VStack(spacing: 0) {
            if !arrangement.rows.isEmpty {
                banner
                    .collapsible(isShown: showsHeader, height: Self.height)
            }
            NumberedTrackList(trackIDs: ids, session: session, sort: $sort, editing: nil) {
                ContentUnavailableView(
                    SmartList.favorites.title, systemImage: SmartList.favorites.systemImage,
                    description: Text(SmartList.favorites.emptyDescription)
                )
            }
        }
        .environment(\.offersPlaylistHeader, true)
        .animation(CollapsibleHeader.motion, value: showsHeader)
        .task(id: session.content.revision) {
            let arranged = await FavoritesArrangement.arrange(session.content.tracks, order: .dateStarred)
            guard !Task.isCancelled else { return }
            arrangement = arranged
        }
    }

    // MARK: - Banner

    private var banner: some View {
        HStack(alignment: .center, spacing: Spacing.xl) {
            Image(systemName: "heart.fill")
                .font(.system(size: Self.badgeSide * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Self.badgeSide, height: Self.badgeSide)
                .glassEffect(.regular.tint(Palette.favorite), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Favorites")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: [
                        Formats.count(arrangement.rows.count, one: String(localized: "song"), many: String(localized: "songs")),
                        Formats.totalDuration(seconds: arrangement.duration)
                    ].joined(separator: " · "))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                }
                .accessibilityElement(children: .combine)
                PlayShuffleButtons(
                    emphasis: .neutral,
                    play: { PagePlayback.play(ids, with: playback) },
                    shuffle: { PagePlayback.shuffle(ids, with: playback) }
                )
                .frame(maxWidth: Self.buttonsWidth)
            }
            Spacer(minLength: Spacing.l)
            if arrangement.artists.count >= Self.minimumArtists {
                artists
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Spacing.xxl)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background { FavoritesBackdrop(coverIDs: arrangement.coverIDs, covers: session.covers) }
        .environment(\.colorScheme, .dark)
    }

    private var artists: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Top Artists")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                ForEach([Self.artistLimit, 4, 3], id: \.self) { limit in
                    artistRow(limit: limit)
                }
            }
        }
    }

    private func artistRow(limit: Int) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            ForEach(arrangement.artists.prefix(limit)) { artist in
                Button {
                    pages.open(.artist(artist.id))
                } label: {
                    FavoriteArtistChip(
                        name: artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name,
                        detail: Formats.count(artist.count, one: String(localized: "song"), many: String(localized: "songs")),
                        coverID: session.content.artistCovers.coverArt(artistKey: artist.id),
                        covers: session.covers
                    )
                }
                .buttonStyle(.plain)
                .help("Show Artist")
            }
        }
        .fixedSize()
    }

    private static let height = PlaylistHeader.height
    private static let badgeSide: CGFloat = 64
    private static let buttonsWidth: CGFloat = 300
    private static let minimumArtists = 3
    private static let artistLimit = 5
}

private struct FavoriteArtistChip: View {
    let name: String
    let detail: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
        VStack(spacing: Spacing.xs) {
            ArtistImage(id: coverID, size: .grid, covers: covers)
                .frame(width: Self.side, height: Self.side)
                .elevation(.tile)
            VStack(spacing: 0) {
                Text(name)
                    .font(.caption.weight(.medium))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
            }
            .lineLimit(1)
        }
        .frame(width: Self.side + Spacing.m)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private static let side: CGFloat = 72
}
#endif
