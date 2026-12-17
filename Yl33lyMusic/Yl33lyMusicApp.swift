import MobileFeature
import Yl33lyMusicCore
import SwiftUI

@main
struct Yl33lyMusicApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        MobileScene(app: app)
    }
}

