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
                .opacity(Self.trackOpacity)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill")
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private static let height: CGFloat = 24
    private static let trackOpacity = 0.7
}

private struct SystemVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        let thumb = Self.thumb
        view.setVolumeThumbImage(thumb, for: .normal)
        view.setVolumeThumbImage(thumb, for: .highlighted)
        return view
    }

    private static let thumbDiameter: CGFloat = 14

    private static var thumb: UIImage {
        let size = CGSize(width: thumbDiameter, height: thumbDiameter)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
        }
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
#endif
