import MacFeature
import NaviTunesCore
import SwiftUI

@main
struct NaviTunesMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()

    var body: some Scene {
        MacScenes(app: app)
    }
}

