import AudioEngine
import OSLog
import SwiftUI

/// NaviTunes für iPhone und iPad. Konto, Mediathek und Wiedergabe sind dieselben wie in der Mac-App
/// (`Shared/Model`); neu sind hier nur die Ansichten und der Umgang mit der Audiositzung von iOS.
@main
struct NaviTunesMobileApp: App {
    @State private var app = AppModel()
    @State private var interruptions = PlaybackInterruptions()

    init() {
        do {
            try PlaybackSession.configure()
        } catch {
            Logger(subsystem: AppProfile.bundleID, category: "Wiedergabe")
                .error("Audiositzung nicht einstellbar: \(String(describing: error), privacy: .public)")
        }
    }

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environment(app)
                .tint(Color("AccentColor"))
                .task {
                    interruptions.start { [app] in app.session?.playback }
                }
        }
    }
}
