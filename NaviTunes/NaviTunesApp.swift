import MobileFeature
import NaviTunesCore
import SwiftUI

/// The iPhone and iPad app's entry point. Everything it shows lives in `MobileFeature`; the app
/// target only owns the model.
@main
struct NaviTunesApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        MobileScene(app: app)
    }
}
