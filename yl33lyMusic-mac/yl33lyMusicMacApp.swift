import MacFeature
import yl33lyMusicCore
import SwiftUI

@main
struct yl33lyMusicMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()

    var body: some Scene {
        MacScenes(app: app)
    }
}

