import Tokens
import SwiftUI

public struct PlayShuffleButtons: View {
    public enum Emphasis: Sendable {
        case accent
        case neutral
        case tinted(Color)
    }

    @Environment(\.self) private var environment
    let emphasis: Emphasis
    let isPlaying: Bool
    let play: () -> Void
    let shuffle: () -> Void

    public init(emphasis: Emphasis = .accent, isPlaying: Bool = false, play: @escaping () -> Void, shuffle: @escaping () -> Void) {
        self.emphasis = emphasis
        self.isPlaying = isPlaying
        self.play = play
        self.shuffle = shuffle
    }

    public var body: some View {
        let buttons = HStack(spacing: Spacing.m) {
            playButton
            shuffleButton
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .controlSize(.large)
        .fontWeight(.semibold)
        switch emphasis {
        case .accent:
            buttons
        case .neutral:
            buttons.tint(Color.primary)
        case .tinted:
            buttons
        }
    }

    @ViewBuilder
    private var shuffleButton: some View {
        let label = Label(String(localized: "Shuffle", bundle: .module), systemImage: "shuffle")
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
        switch emphasis {
        case .tinted(let color):
            Button(action: shuffle) { label.foregroundStyle(color) }
                .buttonStyle(.glass)
                .tint(nil)
        case .accent, .neutral:
            Button(action: shuffle) { label }
                .buttonStyle(.glass)
        }
    }

    @ViewBuilder
    private var playButton: some View {
        let label = Label(
            isPlaying ? String(localized: "Pause", bundle: .module) : String(localized: "Play", bundle: .module),
            systemImage: isPlaying ? "pause.fill" : "play.fill"
        )
        .contentTransition(.symbolEffect(.replace))
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
        switch emphasis {
        case .accent:
            Button(action: play) { label }
                .buttonStyle(.glassProminent)
        case .tinted(let color):
            Button(action: play) { label.foregroundStyle(labelColor(on: color)) }
                .buttonStyle(.glassProminent)
                .tint(color)
        case .neutral:
            Button(action: play) { label }
                .buttonStyle(.glass)
        }
    }

    private func labelColor(on tint: Color) -> Color {
        let resolved = tint.resolve(in: environment)
        let luminance = 0.2126 * resolved.linearRed + 0.7152 * resolved.linearGreen + 0.0722 * resolved.linearBlue
        let contrastWithWhite = 1.05 / (luminance + 0.05)
        return contrastWithWhite < Self.minimumWhiteContrast ? .black : .white
    }

    private static let minimumWhiteContrast: Float = 3
}
