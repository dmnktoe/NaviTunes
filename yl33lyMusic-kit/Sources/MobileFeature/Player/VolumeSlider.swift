#if os(iOS)
import MediaPlayer
import SwiftUI
import Tokens

struct VolumeSlider: View {
    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: "speaker.fill")
                .accessibilityHidden(true)
            SystemVolumeView()
                .frame(height: Self.height)
                .offset(y: Self.trackDrop)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill")
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private static let height: CGFloat = 24
    private static let trackDrop: CGFloat = 1.5
}

private struct SystemVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        let thumb = Self.thumb
        view.setVolumeThumbImage(thumb, for: .normal)
        view.setVolumeThumbImage(thumb, for: .highlighted)
        style(view)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        style(view)
    }

    private func style(_ view: MPVolumeView) {
        for slider in view.subviews.compactMap({ $0 as? UISlider }) {
            slider.minimumTrackTintColor = .white.withAlphaComponent(Self.filledTrackAlpha)
            slider.maximumTrackTintColor = .white.withAlphaComponent(Self.emptyTrackAlpha)
        }
    }

    private static let filledTrackAlpha = 0.7
    private static let emptyTrackAlpha = 0.2

    private static let thumbDiameter: CGFloat = 14

    private static var thumb: UIImage {
        let size = CGSize(width: thumbDiameter, height: thumbDiameter)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
        }
    }
}
#endif
