#if os(iOS)
import AVKit
import NaviTunesCore
import SwiftUI

/// The system button for choosing the output device (AirPlay, Bluetooth, headphones).
struct RoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.tintColor = .label
        view.activeTintColor = UIColor(named: "AccentColor")
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
#endif
