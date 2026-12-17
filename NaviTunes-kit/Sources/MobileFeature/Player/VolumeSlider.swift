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
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill")
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private static let height: CGFloat = 34
}

private struct SystemVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        MPVolumeView(frame: .zero)
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
#endif
