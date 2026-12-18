#if os(iOS)
import NowPlayingShare
import yl33lyMusicCore
import SwiftUI

struct MobileRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true
    @State private var widgetLink: WidgetLink?

    var body: some View {
        Group {
            switch app.stage {
            case .launching:
                ProgressView()
            case .needsSetup:
                SignInView()
            case .ready:
                if let session = app.session {
                    MainTabView(session: session, widgetLink: $widgetLink)
                        .modelContainer(session.library.container)
                        .id(session.library.location.serverID)
                }
            }
        }
        .task { await app.start() }
        .onOpenURL { url in
            widgetLink = WidgetLink(url: url)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, syncOnActivate { app.refreshIfStale() }
            if phase == .background { BackgroundRefresh.schedule() }
        }
    }
}
#endif

