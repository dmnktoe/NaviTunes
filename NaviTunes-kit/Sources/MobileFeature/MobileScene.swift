#if os(iOS)
import AudioEngine
import NaviTunesCore
import OSLog
import SwiftUI

/// NaviTunes for iPhone and iPad. Account, library and playback are the same as in the Mac app
/// (`NaviTunesCore`); only the views and the handling of the iOS audio session are new here.
/// The app target owns the model and hands it in.
public struct MobileScene: Scene {
    let app: AppModel
    @State private var interruptions = PlaybackInterruptions()

    public init(app: AppModel) {
        self.app = app
        do {
            try PlaybackSession.configure()
        } catch {
            Logger(subsystem: AppProfile.bundleID, category: "Playback")
                .error("Audio session couldn't be configured: \(String(describing: error), privacy: .public)")
        }
    }

    public var body: some Scene {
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
#endif
