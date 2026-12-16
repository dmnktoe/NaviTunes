import DesignTokens
import SwiftUI

/// „Wiedergeben“ und „Zufällig“ nebeneinander, als Liquid Glass über dem Inhalt.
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
                Label("Wiedergeben", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            Button(action: shuffle) {
                Label("Zufällig", systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.large)
        .fontWeight(.semibold)
    }
}
