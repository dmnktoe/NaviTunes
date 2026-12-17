#if os(iOS)
import SwiftUI
import Tokens

struct HeroBarTitle: View {
    let title: String
    let isShown: Bool

    var body: some View {
        Text(title)
            .font(.headline)
            .lineLimit(1)
            .opacity(isShown ? 1 : 0)
            .animation(Motion.quick, value: isShown)
            .accessibilityHidden(!isShown)
    }
}
#endif
