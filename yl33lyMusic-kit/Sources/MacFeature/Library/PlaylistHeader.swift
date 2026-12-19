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

    @State private var artworkAccent = HeaderAccentState()

    static let artworkSide: CGFloat = 188
    static let buttonsWidth: CGFloat = 280
    static let titleTracking: CGFloat = -0.4
    static let washOpacity = 0.16
    static let height = artworkSide + DetailHeaderInsets.top + DetailHeaderInsets.bottom
    private static let sampledRows = 60

    private var playback: Playback { session.playback }

    private var rows: [TrackRow] { session.content.rows(for: trackIDs) }

    private var coverIDs: [String] {
        CompilationMosaic.tiles(PlaylistArtwork.coverIDs(of: rows.prefix(Self.sampledRows)))
    }

    private var details: String {
        let duration = rows.reduce(0) { $0 + $1.duration }
        return [Formats.songCount(rows.count), Formats.totalDuration(seconds: duration)].joined(separator: " · ")
    }

    var body: some View {
        let covers = coverIDs
        let accent = artworkAccent.value(for: covers.first, covers: session.covers)
        let accentColor = HeaderAccents.color(accent)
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
                    .animation(Motion.quick, value: accent)
                    .frame(width: Self.buttonsWidth)
                    .disabled(rows.isEmpty)
                }
                .padding(.top, Spacing.m)
            }
            Spacer(minLength: 0)
        }
        .modifier(DetailHeaderInsets())
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(
                colors: [accentColor.opacity(accent == nil ? 0 : Self.washOpacity), .clear],
                startPoint: .top, endPoint: .bottom
            )
            .animation(Motion.quick, value: accent)
        }
        .task(id: covers.first) {
            let resolved = await HeaderAccents.accent(of: covers.first, covers: session.covers)
            guard !Task.isCancelled else { return }
            artworkAccent.update(resolved, for: covers.first)
        }
    }
}

struct DetailHeaderInsets: ViewModifier {
    var horizontal = Spacing.xl

    static let top = Spacing.xl
    static let bottom = Spacing.l

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, horizontal)
            .padding(.top, Self.top)
            .padding(.bottom, Self.bottom)
    }
}

struct HeaderAccentState {
    private var coverID: String?
    private var accent: CoverAccent?

    func value(for id: String?, covers: CoverArtCache) -> CoverAccent? {
        if id == coverID, let accent { return accent }
        return HeaderAccents.cached(id, covers: covers)
    }

    mutating func update(_ accent: CoverAccent?, for id: String?) {
        guard id != coverID || accent != self.accent else { return }
        coverID = id
        self.accent = accent
    }
}

enum HeaderAccents {
    private struct Key: Hashable {
        let cache: ObjectIdentifier
        let coverID: String
    }

    private static var known: [Key: CoverAccent] = [:]
    private static var pending: [Key: Task<CoverAccent?, Never>] = [:]

    static func color(_ accent: CoverAccent?) -> Color {
        if case .color(let color) = accent { return color }
        return .primary
    }

    static func cached(_ id: String?, covers: CoverArtCache) -> CoverAccent? {
        guard let id else { return nil }
        return known[Key(cache: ObjectIdentifier(covers), coverID: id)]
    }

    static func accent(of coverID: String?, covers: CoverArtCache) async -> CoverAccent? {
        guard let coverID else { return nil }
        let key = Key(cache: ObjectIdentifier(covers), coverID: coverID)
        if let accent = known[key] { return accent }
        if let task = pending[key] { return await task.value }
        let task = Task {
            let cached = covers.cachedImage(id: coverID, size: .large)
            let image = if let cached { cached } else { try? await covers.image(id: coverID, size: .large) }
            guard let image else { return nil as CoverAccent? }
            return await CoverAccent.extract(from: image)
        }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        if let result {
            if known.count >= 256, let oldest = known.keys.first { known.removeValue(forKey: oldest) }
            known[key] = result
        }
        return result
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
