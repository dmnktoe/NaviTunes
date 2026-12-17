import SwiftUI
import WidgetFeature
import WidgetKit

@main
struct NaviTunesWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        MostPlayedWidget()
    }
}
