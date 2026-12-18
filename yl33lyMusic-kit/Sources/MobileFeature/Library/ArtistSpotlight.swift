#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

nonisolated struct SpotlightArtist: Sendable, Identifiable, Hashable {
    var id: String
    var name: String
    var songCount: Int
    var playCount: Int
    var albumCover: String?

    @concurrent
    static func pick(from tracks: [TrackRow]) async -> [SpotlightArtist] {
        var artists: [String: SpotlightArtist] = [:]
        var coverPlays: [String: Int] = [:]
        for track in tracks where !track.isCompilation && !track.albumArtist.isEmpty {
            let key = track.albumArtistKey
            var artist = artists[key] ?? SpotlightArtist(id: key, name: track.albumArtist, songCount: 0, playCount: 0)
            artist.songCount += 1
            artist.playCount += track.playCount
            if let cover = track.coverArt, artist.albumCover == nil || track.playCount > coverPlays[key, default: -1] {
                artist.albumCover = cover
                coverPlays[key] = track.playCount
            }
            artists[key] = artist
        }
        return Array(
            artists.values
                .sorted { first, second in
                    if first.playCount != second.playCount { return first.playCount > second.playCount }
                    if first.songCount != second.songCount { return first.songCount > second.songCount }
                    return (first.name, first.id) < (second.name, second.id)
                }
                .prefix(limit)
        )
    }

    private static let limit = 8
}

struct ArtistSpotlightShelf: View {
    let session: AppModel.Session
    let artists: [SpotlightArtist]
    let isPlaceholder: Bool
    let isCompact: Bool
    let margin: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            header
                .padding(.horizontal, margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.m) {
                    if isPlaceholder {
                        ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                            ArtistSpotlightCard(name: Self.placeholderName, detail: Self.placeholderDetail, coverID: nil, covers: session.covers)
                                .containerRelativeFrame(.horizontal, count: columns, span: span, spacing: Spacing.m)
                        }
                    } else {
                        ForEach(artists) { artist in
                            card(artist)
                                .containerRelativeFrame(.horizontal, count: columns, span: span, spacing: Spacing.m)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollClipDisabled()
        }
        .padding(.top, Spacing.xl)
        .padding(.bottom, Spacing.xxl)
        .background { SpotlightBackdrop() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("For You")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.tint)
                Text("Artist Spotlight")
                    .font(.title.weight(.bold))
                    .tracking(Self.titleTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(Self.titleMinimumScale)
                    .accessibilityAddTraits(.isHeader)
                Text("The artists you have on repeat.")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            NavigationLink(value: MobileRoute.artists) {
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: Self.arrowSize, height: Self.arrowSize)
                    .background(.white, in: .circle)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Artists"))
        }
    }

    private func card(_ artist: SpotlightArtist) -> some View {
        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
            ArtistSpotlightCard(
                name: artist.name,
                detail: Formats.count(artist.songCount, one: String(localized: "song"), many: String(localized: "songs")),
                coverID: session.content.artistCovers.coverArt(artistKey: artist.id) ?? artist.albumCover,
                covers: session.covers
            )
        }
        .buttonStyle(PressStyle())
        .overlay(alignment: .bottomTrailing) {
            Button {
                session.playback.playShuffled(trackIDs(of: artist))
            } label: {
                Image(systemName: "shuffle")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: Self.shuffleSize, height: Self.shuffleSize)
                    .glassEffect(.regular.tint(.accentColor), in: .circle)
                    .padding(Spacing.l)
                    .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Shuffle \(artist.name)"))
        }
        .contextMenu {
            Button("Play", systemImage: "play") { session.playback.playInOrder(trackIDs(of: artist)) }
            Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(trackIDs(of: artist)) }
        }
    }

    private func trackIDs(of artist: SpotlightArtist) -> [String] {
        session.content.tracks
            .filter { $0.albumArtistKey == artist.id }
            .sorted(using: TrackSort(.album))
            .map(\.id)
    }

    private var columns: Int { isCompact ? 4 : 3 }
    private var span: Int { isCompact ? 3 : 1 }

    private static let placeholderCount = 2
    private static let placeholderName = "Artist Name"
    private static let placeholderDetail = "24 songs"
    private static let shuffleSize: CGFloat = 40
    private static let arrowSize: CGFloat = 34
    private static let titleTracking: CGFloat = -0.5
    private static let titleMinimumScale: CGFloat = 0.8
}

private struct ArtistSpotlightCard: View {
    let name: String
    let detail: String
    let coverID: String?
    let covers: CoverArtCache

    var body: some View {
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
                    Text(name)
                        .font(.title2.weight(.bold))
                        .tracking(-0.4)
                        .lineLimit(2)
                        .minimumScaleFactor(Self.titleMinimumScale)
                    Text(detail)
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

private struct SpotlightBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [Color.accentColor.opacity(Self.tint), Color.accentColor.opacity(0)],
            startPoint: .top, endPoint: .bottom
        )
        .accessibilityHidden(true)
    }

    private static let tint = 0.16
}
#endif
