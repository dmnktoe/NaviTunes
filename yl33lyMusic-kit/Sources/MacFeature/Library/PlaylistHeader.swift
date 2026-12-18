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
    @Environment(AppModel.self) private var app

    init(kicker: String, title: String, trackIDs: [String], session: AppModel.Session) {
        self.kicker = kicker
        self.title = title
        self.trackIDs = trackIDs
        self.session = session
        let first = PlaylistArtwork.coverIDs(of: session.content.rows(for: Array(trackIDs.prefix(Self.sampledRows)))).first
        _coverAccent = State(initialValue: first.flatMap { HeaderAccents.known[$0] })
    }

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
                HStack(spacing: Spacing.m) {
                    let ids = rows.map(\.id)
                    let isSource = playback.isPlaying(fromAnyOrderOf: ids)
                    PlayShuffleButtons(
                        emphasis: .tinted(accentColor),
                        isPlaying: isSource && playback.isPlaying,
                        play: { isSource ? playback.togglePlayPause() : PagePlayback.play(ids, with: playback) },
                        shuffle: { PagePlayback.shuffle(ids, with: playback) }
                    )
                    .frame(width: Self.buttonsWidth)
                    .disabled(rows.isEmpty)
                    refreshButton
                }
                .padding(.top, Spacing.m)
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
        }
        .tint(accentColor)
        .animation(Motion.standard, value: coverAccent)
        .task(id: covers.first) {
            coverAccent = await HeaderAccents.accent(of: covers.first, covers: session.covers)
        }
    }
}
extension PlaylistHeader {
    private var refreshButton: some View {
        Button {
            app.refresh()
        } label: {
            Image(systemName: "arrow.clockwise")
                .fontWeight(.semibold)
                .symbolEffect(.rotate, options: .repeating, isActive: app.isSynchronizing)
                .frame(height: Self.refreshIconHeight)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .disabled(app.isSynchronizing)
        .help("Sync Library")
        .accessibilityLabel("Sync Library")
    }

    private static let refreshIconHeight: CGFloat = 20
}

enum HeaderAccents {
    static var known: [String: CoverAccent] = [:]

    static func accent(of coverID: String?, covers: CoverArtCache) async -> CoverAccent? {
        guard let coverID else { return nil }
        if let accent = known[coverID] { return accent }
        let cached = covers.cachedImage(id: coverID, size: .large)
        guard let image = if let cached { cached } else { try? await covers.image(id: coverID, size: .large) },
              let accent = await CoverAccent.extract(from: image) else { return nil }
        known[coverID] = accent
        return accent
    }
}
extension View {
    func collapsible(isShown: Bool, height: CGFloat) -> some View {
        frame(height: height, alignment: .top)
            .offset(y: isShown ? 0 : -height * CollapsibleHeader.drift)
            .opacity(isShown ? 1 : 0)
            .frame(height: isShown ? height : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

enum CollapsibleHeader {
    static let drift: CGFloat = 0.3
    static let motion = Animation.smooth(duration: 0.38)
}
#endif
