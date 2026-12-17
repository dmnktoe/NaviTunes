#if os(iOS)
import AudioEngine
import yl33lyMusicCore
import OSLog
import SwiftUI
import Tokens

public struct MobileScene: Scene {
    let app: AppModel
    @State private var interruptions = PlaybackInterruptions()

    public init(app: AppModel) {
        self.app = app
        WidgetCommands.install(app: app)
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
                .tint(Palette.accent)
                .noticeWindow(app.notices)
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

