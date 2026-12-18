#if os(iOS)
import DesignSystem
import yl33lyMusicCore
import SwiftUI
import Tokens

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
        artist.trackIDs(in: session.content.tracks)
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
