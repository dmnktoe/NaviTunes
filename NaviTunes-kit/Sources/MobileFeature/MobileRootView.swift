#if os(iOS)
import NaviTunesCore
import SwiftUI

/// Chooses between launch, sign-in and the actual app.
struct MobileRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true

    var body: some View {
        Group {
            switch app.stage {
            case .launching:
                ProgressView()
            case .needsSetup:
                SignInView()
            case .ready:
                if let session = app.session {
                    MainTabView(session: session)
                        .modelContainer(session.library.container)
                        // Different server, different library: rebuild the views along with their queries.
                        .id(session.library.location.serverID)
                }
            }
        }
        .task { await app.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, syncOnActivate { app.refreshIfStale() }
            if phase == .background { BackgroundRefresh.schedule() }
        }
    }
}
#endif
