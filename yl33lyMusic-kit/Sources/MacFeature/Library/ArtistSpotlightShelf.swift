#if os(macOS)
import DesignSystem
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistSpotlightShelf: View {
    let session: AppModel.Session
    let artists: [SpotlightArtist]
    let isPlaceholder: Bool
    let columns: Int
    let pages: LibraryPageStack

    private var playback: Playback { session.playback }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            header
            LazyVGrid(columns: grid, alignment: .leading, spacing: Spacing.l) {
                if isPlaceholder {
                    ForEach(0..<columns, id: \.self) { _ in
                        ArtistSpotlightCard(name: Self.placeholderName, detail: Self.placeholderDetail, coverID: nil, covers: session.covers)
                    }
                } else {
                    ForEach(artists.prefix(columns)) { artist in
                        card(artist)
                    }
                }
            }
        }
        .padding(Spacing.xl)
        .background {
            LinearGradient(
                colors: [Color.accentColor.opacity(Self.tint), Color.accentColor.opacity(0)],
                startPoint: .top, endPoint: .bottom
            )
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("For You")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.tint)
                Text("Artist Spotlight")
                    .font(.largeTitle.weight(.bold))
                    .tracking(Self.titleTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.titleMinimumScale)
                    .accessibilityAddTraits(.isHeader)
                Text("The artists you have on repeat.")
                    .font(.title3.weight(.medium))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                session.playlists.selection = .artists
            } label: {
                Image(systemName: "arrow.right")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: Self.arrowSize, height: Self.arrowSize)
                    .background(.white, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .accessibilityLabel(Text("Artists"))
            .help(Text("Artists"))
        }
    }

    private func card(_ artist: SpotlightArtist) -> some View {
        Button {
            pages.open(.artist(artist.id))
        } label: {
            ArtistSpotlightCard(
                name: artist.name,
                detail: Formats.count(artist.songCount, one: String(localized: "song"), many: String(localized: "songs")),
                coverID: session.content.artistCovers.coverArt(artistKey: artist.id) ?? artist.albumCover,
                covers: session.covers
            )
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(Text(verbatim: artist.name))
        .overlay(alignment: .bottomTrailing) {
            Button {
                PagePlayback.shuffle(trackIDs(of: artist), with: playback)
            } label: {
                Image(systemName: "shuffle")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: Self.shuffleSize, height: Self.shuffleSize)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
            .padding(Spacing.l)
            .accessibilityLabel(Text("Shuffle \(artist.name)"))
            .help(Text("Shuffle \(artist.name)"))
        }
        .symbolContextMenu {
            let ids = trackIDs(of: artist)
            Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(ids, with: playback) }
            Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(ids, with: playback) }
            Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids) }
            Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids) }
        }
    }

    private func trackIDs(of artist: SpotlightArtist) -> [String] {
        artist.trackIDs(in: session.content.tracks)
    }

    private var grid: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.l, alignment: .top), count: max(columns, 1))
    }

    static let cardMinimum: CGFloat = 220

    private static let cornerRadius: CGFloat = Radius.artwork + Spacing.l
    private static let tint = 0.16
    private static let edgeOpacity = 0.08
    private static let shuffleSize: CGFloat = 40
    private static let arrowSize: CGFloat = 34
    private static let titleTracking: CGFloat = -0.5
    private static let titleMinimumScale: CGFloat = 0.8
    private static let placeholderName = "Artist Name"
    private static let placeholderDetail = "24 songs"
}
#endif
