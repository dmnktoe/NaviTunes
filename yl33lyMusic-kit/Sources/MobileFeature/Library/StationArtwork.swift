#if os(iOS)
import DesignSystem
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct StationArtwork: View {
    let station: InternetRadioStation?

    @State private var image: CGImage?

    var body: some View {
        StationArtworkImage(name: station?.name, image: image)
            .task(id: station?.homePageURL) {
                guard let station else {
                    image = nil
                    return
                }
                image = StationIcons.shared.cachedImage(for: station)
                if image == nil {
                    image = await StationIcons.shared.image(for: station)
                }
            }
    }
}

struct LiveBadge: View {
    let radio: RadioPlayer

    var body: some View {
        HStack(spacing: Spacing.xs + Spacing.xxs) {
            RadioActivity(status: radio.status)
                .frame(width: Self.indicatorWidth, height: Self.indicatorHeight)
            Text(radio.statusText)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(Self.tracking)
                .contentTransition(.opacity)
        }
        .foregroundStyle(.tint)
        .animation(Motion.quick, value: radio.status)
    }

    private static let indicatorWidth: CGFloat = 16
    private static let indicatorHeight: CGFloat = 12
    private static let tracking: CGFloat = 0.6
}

struct RadioActivity: View {
    let status: RadioPlayer.Status

    var body: some View {
        ZStack {
            if status == .loading {
                SpinningArc(lineWidth: Self.lineWidth)
                    .aspectRatio(1, contentMode: .fit)
                    .transition(.opacity)
            } else {
                LiveLevelIndicator(isAnimating: status == .playing)
                    .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: status == .loading)
    }

    private static let lineWidth: CGFloat = 2
}
#endif
