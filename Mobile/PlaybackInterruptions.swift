import AVFAudio
import Foundation

/// Hält die Wiedergabe an, wenn iOS die Audioausgabe braucht oder die Kopfhörer verschwinden.
///
/// - Unterbrechung (Anruf, Wecker, Siri): Das System nimmt der App die Audiositzung; anhalten. Sobald es
///   danach das Weiterspielen empfiehlt und vorher etwas lief, geht es weiter. Die Sitzung übernimmt der
///   Player beim Start wieder selbst (`PlaybackSession.activate`).
/// - Ausgabe weg (Kopfhörer abgezogen, Bluetooth getrennt): anhalten, damit nichts aus dem
///   Lautsprecher weiterläuft.
///
/// Seit iOS 27 meldet die Sitzung Unterbrechungen als „inaktiv geworden“ und „Weiterspielen empfohlen“
/// statt als Beginn und Ende; die Empfehlung kommt auch dann, wenn die störende App ihr Ende nie meldet.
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

    /// Die Rückrufe entstehen in einer Funktion ohne Bindung an den Hauptthread, werten die Mitteilung
    /// dort aus und reichen erst das Ergebnis weiter.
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

    /// Nur wenn das System die Sitzung nimmt; gibt die App sie selbst ab, ist nichts zu tun.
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
            // Eine zweite Unterbrechung während der ersten darf das Merken nicht löschen.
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
