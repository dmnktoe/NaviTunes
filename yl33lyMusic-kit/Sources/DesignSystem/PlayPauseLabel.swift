import SwiftUI
import Tokens

public struct PlayPauseLabel: View {
    let isPlaying: Bool

    public init(isPlaying: Bool) {
        self.isPlaying = isPlaying
    }

    public var body: some View {
        let play = String(localized: "Play", bundle: .module)
        let pause = String(localized: "Pause", bundle: .module)
        Label {
            Text(isPlaying ? pause : play)
                .contentTransition(.interpolate)
        } icon: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
        }
        .animation(Motion.quick, value: isPlaying)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPlaying ? pause : play)
    }
}
