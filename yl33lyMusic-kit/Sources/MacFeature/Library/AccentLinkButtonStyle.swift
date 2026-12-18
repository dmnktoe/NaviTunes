#if os(macOS)
import SwiftUI
import Tokens

struct AccentLinkButtonStyle: ButtonStyle {
    var color = Palette.accent

    func makeBody(configuration: Configuration) -> some View {
        AccentLink(configuration: configuration, color: color)
    }
}

extension ButtonStyle where Self == AccentLinkButtonStyle {
    static var accentLink: AccentLinkButtonStyle { AccentLinkButtonStyle() }

    static func link(_ color: Color) -> AccentLinkButtonStyle { AccentLinkButtonStyle(color: color) }
}

private struct AccentLink: View {
    let configuration: ButtonStyleConfiguration
    let color: Color

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(color)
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
