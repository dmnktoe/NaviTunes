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
            LiveLevelIndicator(isAnimating: radio.status == .playing)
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

    private static let indicatorWidth: CGFloat = 14
    private static let indicatorHeight: CGFloat = 11
    private static let tracking: CGFloat = 0.6
}
#endif
