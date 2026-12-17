#if os(macOS)
import SwiftUI
import Tokens

struct AccentLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AccentLink(configuration: configuration)
    }
}

extension ButtonStyle where Self == AccentLinkButtonStyle {
    static var accentLink: AccentLinkButtonStyle { AccentLinkButtonStyle() }
}

private struct AccentLink: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(Palette.accent)
            .underline(isHovered && isEnabled)
            .opacity(configuration.isPressed ? Self.pressedOpacity : isEnabled ? 1 : Self.disabledOpacity)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .pointerStyle(.link)
    }

    private static let pressedOpacity = 0.6
    private static let disabledOpacity = 0.4
}
#endif
