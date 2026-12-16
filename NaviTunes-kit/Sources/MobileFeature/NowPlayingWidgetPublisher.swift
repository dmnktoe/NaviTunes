#if os(iOS)
import LibraryStore
import NaviTunesCore
import NowPlayingShare
import Observation
import WidgetKit

final class NowPlayingWidgetPublisher {
    static let shared = NowPlayingWidgetPublisher()

    private weak var app: AppModel?
    private var isStarted = false
    private var hasPublished = false
    private var shown: NowPlayingSnapshot?
    private var shownCover: String?
    private var coverTask: Task<Void, Never>?

    func start(app: AppModel) {
        guard !isStarted, NowPlayingShare.isAvailable else { return }
        isStarted = true
        self.app = app
        observe()
    }

    private func observe() {
        guard let app else { return }
        let (track, isPlaying, covers) = withObservationTracking {
            (app.session?.playback.track, app.session?.playback.isPlaying ?? false, app.session?.covers)
        } onChange: { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.observe() }
        }
        publish(track: track, isPlaying: isPlaying, covers: covers)
    }

    private func publish(track: TrackRow?, isPlaying: Bool, covers: CoverArtCache?) {
        let snapshot = track.map { NowPlayingSnapshot(title: $0.title, artist: $0.artist, isPlaying: isPlaying) }
        let cover = track?.coverArt
        guard !hasPublished || snapshot != shown || cover != shownCover else { return }
        if !hasPublished || cover != shownCover {
            shownCover = cover
            coverTask?.cancel()
            NowPlayingShare.writeCover(nil)
            if let cover, let covers {
                coverTask = Task {
                    guard let data = try? await covers.data(id: cover, size: .grid), !Task.isCancelled else { return }
                    NowPlayingShare.writeCover(data)
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
        hasPublished = true
        shown = snapshot
        NowPlayingShare.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
#endif

