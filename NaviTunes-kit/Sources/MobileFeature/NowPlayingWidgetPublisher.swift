#if os(iOS)
import LibraryStore
import NaviTunesCore
import NowPlayingShare
import Observation
import WidgetKit

/// Keeps the Now Playing widget up to date: leaves the current song and its cover where the widget
/// extension can read them (`NowPlayingShare`) and asks WidgetKit to redraw when the song or the play
/// state changes.
///
/// It watches `Playback` from the outside, so playback knows nothing about widgets. Without an App Group
/// (no development team) there is nowhere to write to, and it does nothing.
final class NowPlayingWidgetPublisher {
    static let shared = NowPlayingWidgetPublisher()

    private weak var app: AppModel?
    private var isStarted = false
    /// Nothing written yet in this run: whatever an earlier run left behind is replaced in any case.
    private var hasPublished = false
    private var shown: NowPlayingSnapshot?
    private var shownCover: String?
    private var coverTask: Task<Void, Never>?

    /// Starts watching. Called by every scene that may be the first one (phone and CarPlay); later
    /// calls do nothing.
    func start(app: AppModel) {
        guard !isStarted, NowPlayingShare.isAvailable else { return }
        isStarted = true
        self.app = app
        observe()
    }

    /// Only the song and the play state are observed: the position changes several times a second.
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
