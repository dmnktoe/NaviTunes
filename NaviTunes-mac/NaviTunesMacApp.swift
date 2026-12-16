import MacFeature
import NaviTunesCore
import SwiftUI

/// The Mac app's entry point. Everything it shows lives in `MacFeature`; the app target only owns
/// the model and installs the delegate (Dock menu, keep running without windows).
@main
struct NaviTunesMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()

    var body: some Scene {
        MacScenes(app: app)
    }
}
