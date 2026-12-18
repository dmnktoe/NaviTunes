#if os(iOS)
import LibraryStore
import yl33lyMusicCore
import NowPlayingShare

enum WidgetCommands {
    static func install(app: AppModel) {
        PlaybackRemote.handler = { [weak app] command in
            guard let app else { return }
            await run(command, app: app)
        }
    }

    private static func run(_ command: PlaybackRemoteCommand, app: AppModel) async {
        NowPlayingWidgetPublisher.shared.start(app: app)
        await app.start()
        guard let session = await loadedSession(app) else { return }
        let playback = session.playback
        let radio = session.radio
        if radio.isActive, handle(command, radio: radio) { return }
        switch command {
        case .togglePlayPause:
            if playback.track == nil { await waitForRestoredQueue(playback) }
            let recent = playback.track == nil
                ? BuiltInSmartListRules.recentlyPlayed(in: session.content.tracks, since: session.content.historyStart)
                : []
            if recent.isEmpty {
                playback.togglePlayPause()
            } else {
                playback.play(trackIDs: recent)
            }
        case .next:
            playback.next()
        case .playAlbum(let albumID):
            playback.play(trackIDs: playback.albumTrackIDs(albumID))
        case .playSong(let songID):
            let ranked = BuiltInSmartListRules.mostPlayed(in: session.content.tracks)
            if let index = ranked.firstIndex(of: songID) {
                playback.play(trackIDs: ranked, startAt: index)
            } else {
                playback.play(trackIDs: [songID])
            }
        }
    }

    private static func handle(_ command: PlaybackRemoteCommand, radio: RadioPlayer) -> Bool {
        switch command {
        case .togglePlayPause: radio.togglePlayPause()
        case .next: radio.playAdjacentStation(by: 1)
        case .playAlbum, .playSong: return false
        }
        return true
    }

    private static func loadedSession(_ app: AppModel) async -> AppModel.Session? {
        for _ in 0..<attempts {
            if let session = app.session, session.content.isLoaded { return session }
            if app.stage == .needsSetup { return nil }
            try? await Task.sleep(for: interval)
        }
        return nil
    }

    private static func waitForRestoredQueue(_ playback: Playback) async {
        for _ in 0..<attempts / 2 where playback.track == nil {
            try? await Task.sleep(for: interval)
        }
    }

    private static let attempts = 60
    private static let interval: Duration = .milliseconds(100)
}
#endif
