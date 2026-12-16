import DesignTokens
import SwiftUI

/// "Play" and "Shuffle" side by side, as Liquid Glass above the content.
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
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            Button(action: shuffle) {
                Label(String(localized: "Shuffle", bundle: .module), systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.large)
        .fontWeight(.semibold)
    }
}
