#if os(iOS)
import DesignSystem
import LibraryStore
import LNPopupUI
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlayerPopup: View {
    let session: AppModel.Session
    let close: () -> Void

    @State private var thumbnails: [String: Image] = [:]
    @State private var barProgress: Float = 0
    @AppStorage(SettingsKey.mobilePlayerProgress, store: AppProfile.defaults) private var showsBarProgress = false
    @Environment(\.colorScheme) private var colorScheme

    private var playback: Playback { session.playback }
    private var radio: RadioPlayer { session.radio }

    enum ItemID: Hashable {
        case track(Int)
        case station(String)
        case idle
    }

    var body: some View {
        Group {
            if radio.station != nil {
                RadioNowPlayingScreen(session: session)
            } else {
                NowPlayingScreen(session: session)
            }
        }
        .overlay(alignment: .top) {
            PlayerGrabber(isAdaptive: radio.station != nil, close: close)
        }
        .popupItems(selection: selection) {
            for item in items {
                item
            }
        }
        .task(id: coverIDs) {
            await loadThumbnails(coverIDs)
        }
        .task(id: ProgressTicker(isShown: showsBarProgress, trackID: playback.queue.current?.id, isRunning: playback.isPositionRunning)) {
            guard showsBarProgress else { return }
            repeat {
                let duration = playback.duration
                barProgress = duration > 0 ? Float(min(playback.position(at: .now) / duration, 1)) : 0
                try? await Task.sleep(for: Self.progressInterval)
            } while !Task.isCancelled && playback.isPositionRunning
        }
    }

    private var selection: Binding<ItemID> {
        Binding {
            if let station = radio.station { return .station(station.id) }
            return playback.queue.current.map { .track($0.id) } ?? .idle
        } set: { newValue in
            if case .track(let id) = newValue {
                if id == playback.nextEntry?.id {
                    playback.next()
                } else if id == playback.previousEntry?.id {
                    playback.skipBack()
                }
            }
        }
    }

    private var trackEntries: [Playback.Queue.Entry] {
        var entries: [Playback.Queue.Entry] = []
        for entry in [playback.previousEntry, playback.queue.current, playback.nextEntry].compactMap(\.self)
        where !entries.contains(where: { $0.id == entry.id }) {
            entries.append(entry)
        }
        return entries
    }

    private var coverIDs: [String] {
        trackEntries.compactMap { session.content.row(for: $0.trackID)?.coverArt }
    }

    private var items: [PopupItem<ItemID>] {
        if let station = radio.station {
            return [stationItem(station)]
        }
        let entries = trackEntries
        guard !entries.isEmpty else {
            return [PopupItem(id: .idle, title: String(localized: "Not Playing"))]
        }
        return entries.map(trackItem)
    }

    private func trackItem(_ entry: Playback.Queue.Entry) -> PopupItem<ItemID> {
        let row = entry.id == playback.queue.current?.id ? playback.track : session.content.row(for: entry.trackID)
        return PopupItem(
            id: .track(entry.id),
            title: row?.title ?? String(localized: "Not Playing"),
            subtitle: row?.artist,
            image: barImage(for: row?.coverArt),
            progress: showsBarProgress && entry.id == playback.queue.current?.id ? barProgress : nil
        ) {
            ToolbarItemGroup(placement: .popupBar) {
                let isLoading = playback.status == .loading && entry.id == playback.queue.current?.id
                Button { playback.togglePlayPause() } label: {
                    LoadingRing(systemImage: playback.isPlaying ? "pause.fill" : "play.fill", isLoading: isLoading)
                }
                .accessibilityLabel(playback.isPlaying ? Text("Pause") : Text("Play"))
                .accessibilityValue(isLoading ? Text("Loading…") : Text(verbatim: ""))
                PopupBarButton(title: "Next", systemImage: "forward.fill") { playback.next() }
                    .disabled(playback.nextEntry == nil)
            }
        }
    }

    private func barImage(for coverID: String?) -> Image {
        if let coverID {
            if let image = thumbnails[coverID] { return image }
            if let cached = session.covers.cachedImage(id: coverID, size: .thumbnail) {
                return Image(decorative: cached, scale: 1)
            }
        }
        return placeholder
    }

    private var placeholder: Image {
        if let image = Self.placeholders[colorScheme] { return image }
        let renderer = ImageRenderer(content: BarPlaceholder().environment(\.colorScheme, colorScheme))
        renderer.scale = 1
        guard let image = renderer.cgImage else { return Image(systemName: "music.note") }
        let placeholder = Image(decorative: image, scale: 1)
        Self.placeholders[colorScheme] = placeholder
        return placeholder
    }

    private static var placeholders: [ColorScheme: Image] = [:]
    private static let progressInterval: Duration = .milliseconds(500)

    private func stationItem(_ station: InternetRadioStation) -> PopupItem<ItemID> {
        PopupItem(
            id: .station(station.id),
            title: station.name,
            subtitle: radio.streamTitle ?? radio.statusText,
            image: stationBarImage(station)
        ) {
            ToolbarItemGroup(placement: .popupBar) {
                let isLoading = radio.status == .loading
                Button { radio.togglePlayPause() } label: {
                    LoadingRing(systemImage: radio.isPlaying ? "pause.fill" : "play.fill", isLoading: isLoading)
                }
                .accessibilityLabel(radio.isPlaying ? Text("Pause") : Text("Play"))
                .accessibilityValue(isLoading ? Text("Loading…") : Text(verbatim: ""))
                PopupBarButton(title: "Stop", systemImage: "stop.fill") { radio.stop() }
            }
        }
    }

    private func stationBarImage(_ station: InternetRadioStation) -> Image {
        let artwork = StationBarArtwork(name: station.name, icon: radio.stationImage, isLive: radio.status == .playing)
            .frame(width: StationBarArtwork.side, height: StationBarArtwork.side)
            .environment(\.colorScheme, colorScheme)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = StationBarArtwork.scale
        guard let image = renderer.uiImage else { return Image(systemName: "dot.radiowaves.left.and.right") }
        return Image(uiImage: image)
    }

    private func loadThumbnails(_ ids: [String]) async {
        for id in ids where thumbnails[id] == nil {
            guard let image = try? await session.covers.image(id: id, size: .thumbnail) else { continue }
            guard !Task.isCancelled else { return }
            thumbnails[id] = Image(decorative: image, scale: 1)
        }
    }
}

private struct ProgressTicker: Equatable {
    let isShown: Bool
    let trackID: Int?
    let isRunning: Bool
}

private struct PopupBarButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(uiImage: UIImage(systemName: systemImage, withConfiguration: Self.symbol) ?? UIImage())
            }
        }
    }

    private static let symbol = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
}

private struct BarPlaceholder: View {
    var body: some View {
        Image(systemName: "music.note")
            .font(.system(size: Self.side * Self.symbolScale, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: Self.side, height: Self.side)
            .background(Color(.tertiarySystemFill))
    }

    private static let side = CGFloat(CoverSize.thumbnail.pixels ?? 96)
    private static let symbolScale: CGFloat = 0.38
}

private struct StationBarArtwork: View {
    let name: String
    let icon: CGImage?
    let isLive: Bool

    var body: some View {
        StationArtworkImage(name: name, image: icon)
            .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                if isLive {
                    Circle()
                        .fill(.red)
                        .frame(width: Self.dot, height: Self.dot)
                        .padding(Self.ring)
                        .background(.white, in: .circle)
                        .padding(Self.dotInset)
                }
            }
    }

    static let side: CGFloat = 48
    static let scale: CGFloat = 3
    private static let radius: CGFloat = 8
    private static let dot: CGFloat = 9
    private static let ring: CGFloat = 1.5
    private static let dotInset: CGFloat = 3
}

private struct PlayerGrabber: View {
    let isAdaptive: Bool
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            Capsule()
                .fill(isAdaptive ? AnyShapeStyle(.clear) : AnyShapeStyle(.ultraThinMaterial))
                .overlay(Capsule().fill(isAdaptive ? AnyShapeStyle(.primary.opacity(Self.adaptiveOpacity)) : AnyShapeStyle(Self.fill)))
                .frame(width: Self.width, height: Self.height)
                .frame(width: Self.hitWidth, height: Self.hitHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close"))
    }

    private static let width: CGFloat = 56
    private static let height: CGFloat = 6
    private static let hitWidth: CGFloat = 88
    private static let hitHeight: CGFloat = 24
    private static let fill = Color.white.opacity(0.45)
    private static let adaptiveOpacity = 0.55
}
#endif
