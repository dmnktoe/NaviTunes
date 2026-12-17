import SwiftUI

public struct CoverPlayButton: View {
    let title: String
    let isPlaying: Bool
    let diameter: CGFloat
    let action: () -> Void

    public init(_ title: String, isPlaying: Bool = false, diameter: CGFloat = CoverPlayButton.regular, action: @escaping () -> Void) {
        self.title = title
        self.isPlaying = isPlaying
        self.diameter = diameter
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label(title, systemImage: isPlaying ? "pause.fill" : "play.fill")
                .labelStyle(.iconOnly)
                .font(.system(size: diameter * Self.symbolShare, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(Self.glass.interactive(), in: .circle)
        .shadow(color: .black.opacity(Self.shadowOpacity), radius: Self.shadowRadius, y: Self.shadowY)
    }

    public static let regular: CGFloat = 36
    public static let large: CGFloat = 48
    public static let glass = Glass.clear.tint(.black.opacity(0.55))

    private static let symbolShare: CGFloat = 0.39
    private static let shadowOpacity = 0.3
    private static let shadowRadius: CGFloat = 6
    private static let shadowY: CGFloat = 2
}
