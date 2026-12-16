import SwiftUI

/// Wählt zwischen Start, Anmeldung und der eigentlichen App.
struct MobileRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.syncOnActivate, store: AppProfile.defaults) private var syncOnActivate = true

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
                        // Anderer Server, andere Mediathek: Ansichten samt Abfragen neu aufbauen.
                        .id(session.library.location.serverID)
                }
            }
        }
        .task { await app.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, syncOnActivate { app.refreshIfStale() }
        }
    }
}
