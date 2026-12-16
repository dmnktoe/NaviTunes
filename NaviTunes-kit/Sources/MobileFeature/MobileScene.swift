#if os(iOS)
import AudioEngine
import NaviTunesCore
import OSLog
import SwiftUI

/// NaviTunes for iPhone and iPad. Account, library and playback are the same as in the Mac app
/// (`NaviTunesCore`); only the views and the handling of the iOS audio session are new here.
/// The app target owns the model and hands it in.
///
/// The CarPlay scene is not part of this body: UIKit creates `CarPlaySceneDelegate` from the scene
/// manifest in Info.plist. It shares this model, which is handed to it here.
public struct MobileScene: Scene {
    let app: AppModel
    @State private var interruptions = PlaybackInterruptions()

    public init(app: AppModel) {
        self.app = app
        CarPlaySceneDelegate.model = app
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
                    NowPlayingWidgetPublisher.shared.start(app: app)
                }
        }
        .defaultAppStorage(AppProfile.defaults)
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [app] in
            await BackgroundRefresh.run(app: app)
        }
    }
}
#endif
