#if os(iOS)
import AVFAudio

/// iOS shares the audio hardware between all apps through `AVAudioSession`. macOS has no such thing.
///
/// The "playback" category keeps the music going while the screen is locked and the device is muted;
/// "long-form audio" lets the system treat AirPlay and headphones as it does for a music app. The session
/// posts interruptions (call, alarm) and unplugged headphones as notifications; the app reacts to them,
/// not the player.
public enum PlaybackSession {
    /// Sets the category. Call once at app launch, before anything plays.
    public static func configure() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    /// Takes over the audio output. Call before every start of the engine; calling it repeatedly is harmless.
    public static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback {
            try configure()
        }
        try session.setActive(true)
    }

    /// Releases the audio output so that interrupted apps can resume.
    public static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
#endif
