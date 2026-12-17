import MacFeature
import Yl33lyMusicCore
import SwiftUI

@main
struct Yl33lyMusicMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()

    var body: some Scene {
        MacScenes(app: app)
    }
}

