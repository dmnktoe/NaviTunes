import MobileFeature
import yl33lyMusicCore
import SwiftUI

@main
struct yl33lyMusicApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        MobileScene(app: app)
    }
}

