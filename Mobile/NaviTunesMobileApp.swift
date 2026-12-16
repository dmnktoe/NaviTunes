import AudioEngine
import OSLog
import SwiftUI

/// NaviTunes for iPhone and iPad. Account, library and playback are the same as in the Mac app
/// (`Shared/Model`); only the views and the handling of the iOS audio session are new here.
@main
struct NaviTunesMobileApp: App {
    @State private var app = AppModel()
    @State private var interruptions = PlaybackInterruptions()

    init() {
        do {
            try PlaybackSession.configure()
        } catch {
            Logger(subsystem: AppProfile.bundleID, category: "Playback")
                .error("Audio session couldn't be configured: \(String(describing: error), privacy: .public)")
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
