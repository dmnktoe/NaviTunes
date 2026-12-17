import Tokens
import SwiftUI

public struct PlayShuffleButtons: View {
    let play: () -> Void
    let shuffle: () -> Void

    public init(play: @escaping () -> Void, shuffle: @escaping () -> Void) {
        self.play = play
        self.shuffle = shuffle
    }

    public var body: some View {
        HStack(spacing: Spacing.m) {
            Button(action: play) {
                Label(String(localized: "Play", bundle: .module), systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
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
    }
}

