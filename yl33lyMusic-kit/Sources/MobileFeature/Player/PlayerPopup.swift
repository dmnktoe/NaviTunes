#if os(iOS)
import LibraryStore
import LNPopupUI
import NavidromeKit
import yl33lyMusicCore
import SwiftUI

struct PlayerPopup: View {
    let session: AppModel.Session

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
                Button(
                    playback.isPlaying ? "Pause" : "Play",
                    systemImage: playback.isPlaying ? "pause.fill" : "play.fill"
                ) {
                    playback.togglePlayPause()
                }
                Button("Next", systemImage: "forward.fill") { playback.next() }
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
                Button(
                    radio.isPlaying ? "Pause" : "Play",
                    systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
                ) {
                    radio.togglePlayPause()
                }
                Button("Stop", systemImage: "stop.fill") { radio.stop() }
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
#endif
