#if os(iOS)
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
            PlayerGrabber(close: close)
        }
        .popupItems(selection: selection) {
            for item in items {
                item
            }
        }
        .task(id: coverIDs) {
            await loadThumbnails(coverIDs)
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
        let image = row?.coverArt.flatMap { thumbnails[$0] } ?? Image(systemName: "music.note")
        return PopupItem(
            id: .track(entry.id),
            title: row?.title ?? String(localized: "Not Playing"),
            subtitle: row?.artist,
            image: image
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

    private func stationItem(_ station: InternetRadioStation) -> PopupItem<ItemID> {
        PopupItem(
            id: .station(station.id),
            title: station.name,
            subtitle: radio.streamTitle ?? radio.statusText,
            image: Image(systemName: "dot.radiowaves.left.and.right")
        ) {
            ToolbarItemGroup(placement: .popupBar) {
                PopupBarButton(
                    title: radio.isPlaying ? "Pause" : "Play",
                    systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
                ) {
                    radio.togglePlayPause()
                }
                PopupBarButton(title: "Stop", systemImage: "stop.fill") { radio.stop() }
            }
        }
    }

    private func loadThumbnails(_ ids: [String]) async {
        for id in ids where thumbnails[id] == nil {
            guard let image = try? await session.covers.image(id: id, size: .thumbnail) else { continue }
            guard !Task.isCancelled else { return }
            thumbnails[id] = Image(decorative: image, scale: 1)
        }
    }
}

private struct LoadingRing: View {
    let systemImage: String
    let isLoading: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isLoading)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            ZStack {
                Group {
                    Circle()
                        .stroke(.tint.opacity(Self.trackOpacity), lineWidth: Self.lineWidth)
                    Circle()
                        .trim(from: 0, to: Self.arc)
                        .stroke(.tint, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(turn * 360 - 90))
                }
                .opacity(isLoading ? 1 : 0)
                Image(systemName: systemImage)
                    .font(.system(size: Self.glyph, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: Self.side, height: Self.side)
            .animation(Motion.quick, value: isLoading)
        }
    }

    private static let side: CGFloat = 30
    private static let glyph: CGFloat = 13
    private static let lineWidth: CGFloat = 2
    private static let arc: CGFloat = 0.28
    private static let trackOpacity = 0.15
    private static let period: Double = 0.9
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

private struct PlayerGrabber: View {
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Self.fill))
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
}
#endif
