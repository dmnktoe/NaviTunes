#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct NowPlayingScreen: View {
    let session: AppModel.Session

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(Navigator.self) private var navigator: Navigator?
    @State private var showsQueue = false
    @State private var showsLyrics = false
    @State private var palette = ArtworkPalette.neutral
    @AppStorage(SettingsKey.mobilePlayerBackground, store: AppProfile.defaults) private var background = PlayerBackground.colors

    private var playback: Playback { session.playback }

    private static let controlsWidth = CoverMetric.heroMaximum + 2 * Spacing.xxl

    var body: some View {
        Group {
            if sizeClass == .regular || verticalSizeClass == .compact {
                wideLayout
            } else {
                narrowLayout
            }
        }
        .background { backdrop }
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .sheet(isPresented: $showsQueue) {
            QueueScreen(session: session)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showsLyrics) {
            LyricsScreen(session: session)
                .preferredColorScheme(.dark)
        }
        .task(id: playback.track?.id) {
            guard let track = playback.track else { return }
            await MenuIcon.preload(track, in: session)
        }
        .task(id: playback.track?.coverArt) {
            guard let id = playback.track?.coverArt,
                  let image = try? await session.covers.image(id: id, size: .large) else {
                palette = .neutral
                return
            }
            let extracted = await ArtworkPalette.extract(from: image)
            guard !Task.isCancelled else { return }
            palette = extracted
        }
    }

    @ViewBuilder
    private var backdrop: some View {
        switch background {
        case .colors:
            ArtworkBackground(palette: palette)
        case .artwork:
            BlurredArtworkBackground(coverID: playback.track?.coverArt, covers: session.covers)
        case .black:
            Color.black
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }

    private var narrowLayout: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                heroGlow
                    .frame(width: proxy.size.width, height: (proxy.size.width + proxy.safeAreaInsets.top) * Self.glowReach)
                    .clipped()
                    .ignoresSafeArea(edges: .top)
                heroArtwork
                    .frame(width: proxy.size.width, height: proxy.size.width + proxy.safeAreaInsets.top)
                    .clipped()
                    .ignoresSafeArea(edges: .top)
                VStack(spacing: Spacing.xl) {
                    Spacer(minLength: 0)
                    controls
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.bottom, Spacing.l)
            }
        }
    }

    private var wideLayout: some View {
        HStack(spacing: Spacing.xxl) {
            CoverView(id: playback.track?.coverArt, size: .large, covers: session.covers)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
                .scaleEffect(playback.isPlaying ? 1 : Self.pausedScale)
                .animation(Motion.quick, value: playback.isPlaying)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: Spacing.xl) {
                Spacer(minLength: 0)
                controls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: Self.controlsWidth)
        }
        .padding(Spacing.xxl)
    }

    private var heroArtwork: some View {
        CoverView(id: playback.track?.coverArt, size: .large, covers: session.covers)
            .scaledToFill()
            .mask { Self.fade(from: Self.fadeStart) }
            .accessibilityHidden(true)
    }

    private var heroGlow: some View {
        CoverView(id: playback.track?.coverArt, size: .large, covers: session.covers)
            .scaledToFill()
            .blur(radius: Self.glowBlur, opaque: true)
            .opacity(Self.glowOpacity)
            .mask { Self.fade(from: Self.glowFadeStart) }
            .accessibilityHidden(true)
    }

    private static func fade(from start: Double) -> LinearGradient {
        let steps = (0...fadeSteps).map { step in
            let progress = Double(step) / Double(fadeSteps)
            let eased = progress * progress * (3 - 2 * progress)
            return Gradient.Stop(color: .black.opacity(1 - eased), location: start + (1 - start) * progress)
        }
        return LinearGradient(stops: [.init(color: .black, location: 0)] + steps, startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder
    private var controls: some View {
        titleRow
        PlaybackScrubber(playback: playback)
        transport
        VolumeSlider()
        bottomRow
    }

    private var titleLine: some View {
        let albumID = playback.track?.albumID
        return Button {
            if let albumID { navigator?.show(.album(albumID)) }
        } label: {
            MarqueeText(
                text: playback.track?.title ?? String(localized: "Not Playing"),
                style: .title3, weight: .semibold
            )
            .allowsHitTesting(false)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(navigator == nil || albumID == nil)
        .accessibilityLabel(Text(playback.track?.title ?? String(localized: "Not Playing")))
        .accessibilityHint(Text("Go to Album"))
    }

    @ViewBuilder
    private func artistLine(_ track: TrackRow) -> some View {
        let artists = track.linkedArtists
        let label = MarqueeText(text: track.creditedArtistNames, style: .title3, color: .secondaryLabel)
            .allowsHitTesting(false)
            .contentShape(.rect)
        Group {
            if artists.count > 1 {
                Menu {
                    ForEach(artists) { artist in
                        Button {
                            navigator?.show(.artist(key: artist.key, name: artist.name))
                        } label: {
                            Label { Text(verbatim: artist.name) } icon: { MenuIcon.artist(artist, in: session) }
                        }
                    }
                } label: {
                    label
                }
                .menuIndicator(.hidden)
            } else {
                Button {
                    if let artist = artists.first {
                        navigator?.show(.artist(key: artist.key, name: artist.name))
                    }
                } label: {
                    label
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(navigator == nil)
        .accessibilityLabel(Text(track.creditedArtistNames))
        .accessibilityHint(Text("Go to Artist"))
    }

    private var titleRow: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                titleLine
                if let track = playback.track {
                    artistLine(track)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track = playback.track {
                let row = session.content.row(for: track.id) ?? track
                Button(
                    row.isStarred ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: row.isStarred ? "heart.fill" : "heart"
                ) {
                    session.content.setStarred(!row.isStarred, for: [row.id])
                }
                .buttonStyle(CircleStyle(highlight: row.isStarred ? Palette.favorite : nil))
                .contentTransition(.symbolEffect(.replace))
                Menu {
                    TrackMenu(track: row, session: session)
                } label: {
                    Label("More", systemImage: "ellipsis")
                        .modifier(CircleLabel())
                }
            }
        }
        .labelStyle(.iconOnly)
        .sensoryFeedback(trigger: favoriteState) { old, new in
            guard old.trackID == new.trackID, old.isStarred != new.isStarred else { return nil }
            return new.isStarred ? .impact(weight: .medium) : .impact(weight: .light)
        }
    }

    private var favoriteState: FavoriteState {
        let row = playback.track.map { session.content.row(for: $0.id) ?? $0 }
        return FavoriteState(trackID: row?.id, isStarred: row?.isStarred ?? false)
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button("Previous", systemImage: "backward.fill") { playback.previous() }
                .font(.title)
            Spacer()
            Button(
                playback.isPlaying ? "Pause" : "Play",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
            ) {
                playback.togglePlayPause()
            }
            .font(.system(size: Self.playSymbolSize))
            .frame(width: Self.playButtonSide, height: Self.playButtonSide)
            .contentTransition(.symbolEffect(.replace, options: .speed(Self.playSymbolSpeed)))
            Spacer()
            Button("Next", systemImage: "forward.fill") { playback.next() }
                .font(.title)
            Spacer()
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.primary)
        .disabled(playback.track == nil)
    }

    private var bottomRow: some View {
        HStack {
            Button("Shuffle", systemImage: "shuffle") {
                playback.setShuffled(!playback.isShuffled)
            }
            .buttonStyle(ToggleStyle(isOn: playback.isShuffled))
            .accessibilityValue(playback.isShuffled ? "On" : "Off")
            Spacer()
            Button("Repeat", systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat") {
                playback.cycleRepeatMode()
            }
            .buttonStyle(ToggleStyle(isOn: playback.repeatMode != .off))
            .accessibilityValue(repeatDescription)
            Spacer()
            RoutePickerButton()
                .frame(width: Self.routeSide, height: Self.routeSide)
                .accessibilityLabel("Output Device")
            Spacer()
            Button("Lyrics", systemImage: "quote.bubble") { showsLyrics = true }
                .buttonStyle(ToggleStyle(isOn: false))
                .disabled(playback.track == nil)
            Spacer()
            Button("Up Next", systemImage: "list.bullet") { showsQueue = true }
                .buttonStyle(ToggleStyle(isOn: false))
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .sensoryFeedback(.selection, trigger: playback.isShuffled)
        .sensoryFeedback(.selection, trigger: playback.repeatMode)
    }

    private var repeatDescription: String {
        switch playback.repeatMode {
        case .off: String(localized: "Off")
        case .all: String(localized: "All")
        case .one: String(localized: "One Song")
        }
    }

    private static let fadeStart = 0.45
    private static let fadeSteps = 12
    private static let glowReach = 1.45
    private static let glowFadeStart = 0.35
    private static let glowBlur: CGFloat = 60
    private static let glowOpacity = 0.7
    private static let pausedScale = 0.86
    private static let playSymbolSize: CGFloat = 48
    private static let playSymbolSpeed = 2.0
    private static let playButtonSide: CGFloat = 64
    private static let routeSide: CGFloat = 28
}

private struct FavoriteState: Equatable {
    var trackID: String?
    var isStarred: Bool
}

private struct CircleLabel: ViewModifier {
    var highlight: Color?

    func body(content: Content) -> some View {
        content
            .font(.body.weight(.semibold))
            .foregroundStyle(highlight.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .frame(width: Self.side, height: Self.side)
            .background(.white.opacity(Self.fillOpacity), in: .circle)
    }

    static let side: CGFloat = 34
    static let fillOpacity = 0.16
}

private struct CircleStyle: ButtonStyle {
    var highlight: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(CircleLabel(highlight: highlight))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct ToggleStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(Spacing.xs + Spacing.xxs)
            .background(.white.opacity(isOn ? CircleLabel.fillOpacity : 0), in: .rect(cornerRadius: Radius.tile, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct PlaybackScrubber: View {
    let playback: Playback

    @AppStorage(SettingsKey.mobileShowsRemaining, store: AppProfile.defaults) private var showsRemaining = true
    @State private var scrub: TimeInterval?
    @State private var scrubStart: TimeInterval?

    private static let barHeight: CGFloat = 6
    private static let activeBarHeight: CGFloat = 12
    private static let touchHeight: CGFloat = 28
    private static let accessibilityStep: TimeInterval = 15
    private static let bufferedOpacity = 0.14

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
            scrubber(at: playback.position(at: context.date))
        }
    }

    private func scrubber(at playbackPosition: TimeInterval) -> some View {
        let duration = max(playback.duration, 1)
        let position = min(scrub ?? playbackPosition, duration)
        let isScrubbing = scrub != nil
        let isPinned = scrub.map { $0 <= 0 || $0 >= duration } ?? false
        let isLoading = playback.status == .loading

        return VStack(spacing: Spacing.s) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                Capsule()
                    .fill(.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        if let downloaded = playback.downloaded, downloaded < 1 {
                            Rectangle()
                                .fill(.white.opacity(Self.bufferedOpacity))
                                .frame(width: width * downloaded)
                        }
                    }
                    .overlay {
                        if isLoading { LoadingSweep() }
                    }
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(.white.opacity(isScrubbing ? 1 : 0.8))
                            .frame(width: width * position / duration)
                    }
                    .clipShape(.capsule)
                    .frame(height: isScrubbing ? Self.activeBarHeight : Self.barHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let start = scrubStart ?? position
                                scrubStart = start
                                scrub = min(max(start + value.translation.width / width * duration, 0), duration)
                            }
                            .onEnded { _ in
                                if let scrub { playback.seek(to: scrub) }
                                scrub = nil
                                scrubStart = nil
                            }
                    )
            }
            .frame(height: Self.touchHeight)
            .padding(.horizontal, isScrubbing ? -Spacing.xs : 0)
            .animation(Motion.quick, value: isScrubbing)
            .sensoryFeedback(.impact(weight: .light), trigger: isScrubbing) { old, new in !old && new }
            .sensoryFeedback(.impact(flexibility: .rigid), trigger: isPinned) { old, new in !old && new }
            .disabled(playback.track == nil)
            .accessibilityElement()
            .accessibilityLabel("Playback Position")
            .accessibilityValue(Formats.trackTime(seconds: Int(position)))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: playback.seek(to: min(position + Self.accessibilityStep, duration))
                case .decrement: playback.seek(to: max(position - Self.accessibilityStep, 0))
                @unknown default: break
                }
            }

            HStack {
                Text(Formats.trackTime(seconds: Int(position)))
                Spacer()
                if isLoading {
                    Text("Loading…")
                        .skeletonShimmer()
                        .transition(.opacity)
                    Spacer()
                }
                Button {
                    showsRemaining.toggle()
                } label: {
                    Text(showsRemaining ? "−" + Formats.trackTime(seconds: Int(duration - position)) : Formats.trackTime(seconds: Int(duration)))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsRemaining ? Text("Remaining Time") : Text("Duration"))
                .accessibilityHint(Text("Switches between remaining time and duration"))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(isScrubbing ? .primary : .secondary)
            .animation(Motion.standard, value: isLoading)
        }
    }
}

private struct LoadingSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            GeometryReader { proxy in
                let band = proxy.size.width * Self.bandFraction
                if reduceMotion {
                    Rectangle()
                        .fill(.white.opacity(Self.peakOpacity * (0.5 + 0.5 * sin(phase * 2 * .pi))))
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0), location: 0),
                            .init(color: .white.opacity(Self.peakOpacity), location: 0.7),
                            .init(color: .white.opacity(0), location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: band)
                    .offset(x: -band + (proxy.size.width + band) * Self.ease(phase))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private static func ease(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private static let period: Double = 1.4
    private static let bandFraction: CGFloat = 0.45
    private static let peakOpacity = 0.55
}
#endif

