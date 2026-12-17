#if os(iOS)
import AVFAudio

public enum PlaybackSession {
    public static func configure() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    public static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback {
            try configure()
        }
        try session.setActive(true)
    }

    public static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
#endif

