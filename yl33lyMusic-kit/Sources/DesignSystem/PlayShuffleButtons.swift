import Tokens
import SwiftUI

public struct PlayShuffleButtons: View {
    public enum Emphasis: Sendable {
        case accent
        case neutral
        case monochrome
    }

    let emphasis: Emphasis
    let play: () -> Void
    let shuffle: () -> Void

    public init(emphasis: Emphasis = .accent, play: @escaping () -> Void, shuffle: @escaping () -> Void) {
        self.emphasis = emphasis
        self.play = play
        self.shuffle = shuffle
    }

    public var body: some View {
        let buttons = HStack(spacing: Spacing.m) {
            playButton
            Button(action: shuffle) {
                Label(String(localized: "Shuffle", bundle: .module), systemImage: "shuffle")
                    .labelStyle(.titleAndIcon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .controlSize(.large)
        .fontWeight(.semibold)
        if emphasis == .accent {
            buttons
        } else {
            buttons.tint(Color.primary)
        }
    }

    @ViewBuilder
    private var playButton: some View {
        let label = Label(String(localized: "Play", bundle: .module), systemImage: "play.fill")
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
        switch emphasis {
        case .accent:
            Button(action: play) { label }
                .buttonStyle(.glassProminent)
        case .monochrome:
            Button(action: play) { label.foregroundStyle(.background) }
                .buttonStyle(.glassProminent)
        case .neutral:
            Button(action: play) { label }
                .buttonStyle(.glass)
        }
    }
}
