import SwiftUI
import WidgetFeature
import WidgetKit

/// The widget extension's entry point. The widgets themselves live in `WidgetFeature`.
@main
struct NaviTunesWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
    }
}
