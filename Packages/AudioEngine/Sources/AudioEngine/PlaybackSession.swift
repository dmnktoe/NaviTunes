#if os(iOS)
import AVFAudio

/// iOS teilt die Audiohardware zwischen allen Apps über die `AVAudioSession`. Auf macOS gibt es sie nicht.
///
/// Die Kategorie „Wiedergabe“ lässt die Musik bei gesperrtem Bildschirm und stummgeschaltetem Gerät
/// weiterlaufen; „lange Inhalte“ erlaubt dem System, AirPlay und Kopfhörer wie bei einer Musik-App zu
/// behandeln. Unterbrechungen (Anruf, Wecker) und abgezogene Kopfhörer meldet die Sitzung als
/// Mitteilungen; darauf reagiert die App, nicht der Player.
public enum PlaybackSession {
    /// Stellt die Kategorie ein. Einmal beim Start der App aufzurufen, bevor etwas spielt.
    public static func configure() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    /// Übernimmt die Audioausgabe. Vor jedem Start der Engine aufzurufen; mehrfach schadet nicht.
    public static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback {
            try configure()
        }
        try session.setActive(true)
    }

    /// Gibt die Audioausgabe zurück, damit unterbrochene Apps weiterspielen können.
    public static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
#endif
