import MobileFeature
import NaviTunesCore
import SwiftUI

@main
struct NaviTunesApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        MobileScene(app: app)
    }
}

