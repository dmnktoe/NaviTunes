import AVFAudio
import Foundation

/// Hält die Wiedergabe an, wenn iOS die Audioausgabe braucht oder die Kopfhörer verschwinden.
///
/// - Unterbrechung (Anruf, Wecker, Siri): anhalten; danach weiterspielen, wenn das System es empfiehlt
///   und vorher etwas lief.
/// - Ausgabe weg (Kopfhörer abgezogen, Bluetooth getrennt): anhalten, damit nichts aus dem
///   Lautsprecher weiterläuft.
final class PlaybackInterruptions {
    private var observers: [any NSObjectProtocol] = []
    private var playback: () -> Playback? = { nil }
    private var resumesAfterInterruption = false

    private nonisolated enum Signal: Sendable {
        case interruptionBegan
        case interruptionEnded(shouldResume: Bool)
        case outputLost
    }

    func start(playback: @escaping () -> Playback?) {
        self.playback = playback
        guard observers.isEmpty else { return }
        observers = Self.observe { [weak self] signal in self?.handle(signal) }
    }

    /// Die Mitteilungen kommen auf einem beliebigen Thread. Deshalb entstehen die Rückrufe in einer
    /// Funktion ohne Bindung an den Hauptthread, werten dort aus und reichen erst das Ergebnis weiter.
    private nonisolated static func observe(
        _ handler: @escaping @MainActor @Sendable (Signal) -> Void
    ) -> [any NSObjectProtocol] {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        return [
            center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: session, queue: nil
            ) { notification in
                guard let signal = Self.interruption(from: notification.userInfo) else { return }
                Task { @MainActor in handler(signal) }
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

    private nonisolated static func interruption(from userInfo: [AnyHashable: Any]?) -> Signal? {
        guard let raw = userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return nil }
        switch type {
        case .began:
            return .interruptionBegan
        case .ended:
            let options = (userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            return .interruptionEnded(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    private func handle(_ signal: Signal) {
        guard let playback = playback() else { return }
        switch signal {
        case .interruptionBegan:
            resumesAfterInterruption = playback.isPlaying
            playback.pause()
        case .interruptionEnded(let shouldResume):
            if shouldResume, resumesAfterInterruption { playback.resume() }
            resumesAfterInterruption = false
        case .outputLost:
            resumesAfterInterruption = false
            playback.pause()
        }
    }
}
