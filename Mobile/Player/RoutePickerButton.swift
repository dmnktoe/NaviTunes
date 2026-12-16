import AVKit
import SwiftUI

/// Der Systemknopf für die Wahl des Ausgabegeräts (AirPlay, Bluetooth, Kopfhörer).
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
