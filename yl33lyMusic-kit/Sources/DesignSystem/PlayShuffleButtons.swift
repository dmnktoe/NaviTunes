import Tokens
import SwiftUI

public struct PlayShuffleButtons: View {
    public enum Emphasis: Sendable {
        case accent
        case neutral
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
        if emphasis == .neutral {
            buttons.tint(Color.primary)
        } else {
            buttons
        }
    }

    @ViewBuilder
    private var playButton: some View {
        let button = Button(action: play) {
            Label(String(localized: "Play", bundle: .module), systemImage: "play.fill")
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity)
        }
        switch emphasis {
        case .accent:
            button.buttonStyle(.glassProminent)
        case .neutral:
            button.buttonStyle(.glass)
        }
    }
}

