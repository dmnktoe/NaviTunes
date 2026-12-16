#if os(iOS)
import AVFAudio
import Foundation
import NaviTunesCore

/// Pauses playback when iOS needs the audio output or the headphones go away.
///
/// - Interruption (call, alarm, Siri): the system takes the audio session away from the app; pause. As soon
///   as it then recommends resuming and something was playing before, playback continues. The player
///   takes the session back by itself when it starts (`PlaybackSession.activate`).
/// - Output gone (headphones unplugged, Bluetooth disconnected): pause, so nothing keeps playing from
///   the speaker.
///
/// Since iOS 27 the session reports interruptions as “became inactive” and “resumption recommended”
/// instead of begin and end; the recommendation arrives even if the interrupting app never reports its end.
final class PlaybackInterruptions {
    private var observers: [any NSObjectProtocol] = []
    private var playback: () -> Playback? = { nil }
    private var resumesAfterInterruption = false

    private nonisolated enum Signal: Sendable {
        case interrupted
        case resumption(shouldResume: Bool)
        case outputLost
    }

    func start(playback: @escaping () -> Playback?) {
        self.playback = playback
        guard observers.isEmpty else { return }
        observers = Self.observe { [weak self] signal in self?.handle(signal) }
    }

    /// The callbacks are created in a function not bound to the main thread, evaluate the notification
    /// there and only forward the result.
    private nonisolated static func observe(
        _ handler: @escaping @MainActor @Sendable (Signal) -> Void
    ) -> [any NSObjectProtocol] {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        return [
            center.addObserver(
                forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: nil
            ) { notification in
                guard Self.isSystemInterruption(notification.userInfo) else { return }
                Task { @MainActor in handler(.interrupted) }
            },
            center.addObserver(
                forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: nil
            ) { notification in
                guard let shouldResume = Self.resumptionRecommendation(notification.userInfo) else { return }
                Task { @MainActor in handler(.resumption(shouldResume: shouldResume)) }
            },
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: session, queue: nil
            ) { notification in
                guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
                Task { @MainActor in handler(.outputLost) }
            },
        ]
    }

    /// Only when the system takes the session; if the app gives it up itself, there's nothing to do.
    private nonisolated static func isSystemInterruption(_ userInfo: [AnyHashable: Any]?) -> Bool {
        guard let context = userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
        else { return false }
        switch context.source {
        case .system: return true
        case .app: return false
        @unknown default: return false
        }
    }

    private nonisolated static func resumptionRecommendation(_ userInfo: [AnyHashable: Any]?) -> Bool? {
        guard let context = userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
        else { return nil }
        switch context.recommendation {
        case .shouldResume: return true
        case .shouldNotResume: return false
        @unknown default: return false
        }
    }

    private func handle(_ signal: Signal) {
        guard let playback = playback() else { return }
        switch signal {
        case .interrupted:
            // A second interruption during the first must not clear what was remembered.
            resumesAfterInterruption = resumesAfterInterruption || playback.isPlaying
            playback.pause()
        case .resumption(let shouldResume):
            if shouldResume, resumesAfterInterruption { playback.resume() }
            resumesAfterInterruption = false
        case .outputLost:
            resumesAfterInterruption = false
            playback.pause()
        }
    }
}
#endif
