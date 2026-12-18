#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlaylistHeader: View {
    let kicker: String
    let title: String
    let trackIDs: [String]
    let session: AppModel.Session

    @State private var coverAccent: CoverAccent?

    static let artworkSide: CGFloat = 188
    static let buttonsWidth: CGFloat = 280
    static let titleTracking: CGFloat = -0.4
    static let washOpacity = 0.16
    static let height = artworkSide + Spacing.xl + Spacing.l
    private static let sampledRows = 60

    private var playback: Playback { session.playback }

    private var rows: [TrackRow] { session.content.rows(for: trackIDs) }

    private var coverIDs: [String] {
        CompilationMosaic.tiles(PlaylistArtwork.coverIDs(of: rows.prefix(Self.sampledRows)))
    }

    private var accentColor: Color {
        switch coverAccent {
        case .color(let color): color
        case .monochrome, nil: Color.primary
        }
    }

    private var details: String {
        let duration = rows.reduce(0) { $0 + $1.duration }
        return [Formats.songCount(rows.count), Formats.totalDuration(seconds: duration)].joined(separator: " · ")
    }

    var body: some View {
        let covers = coverIDs
        HStack(alignment: .bottom, spacing: Spacing.xxl) {
            PlaylistArtwork(coverIDs: covers, covers: session.covers)
                .frame(width: Self.artworkSide, height: Self.artworkSide)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(kicker)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .tracking(Self.titleTracking)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                if !rows.isEmpty {
                    Text(details)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.top, Spacing.xxs)
                }
                PlayShuffleButtons(
                    emphasis: .tinted(accentColor),
                    play: { PagePlayback.play(rows.map(\.id), with: playback) },
                    shuffle: { PagePlayback.shuffle(rows.map(\.id), with: playback) }
                )
                .frame(width: Self.buttonsWidth)
                .padding(.top, Spacing.m)
                .disabled(rows.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xl)
        .padding(.bottom, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(
                colors: [accentColor.opacity(coverAccent == nil ? 0 : Self.washOpacity), .clear],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        }
        .tint(accentColor)
        .animation(Motion.standard, value: coverAccent)
        .task(id: covers.first) {
            coverAccent = nil
            guard let first = covers.first, let image = try? await session.covers.image(id: first, size: .large) else { return }
            let accent = await CoverAccent.extract(from: image)
            guard !Task.isCancelled else { return }
            coverAccent = accent
        }
    }
}
#endif
