import SwiftUI
import Tokens

public struct PlayPauseIcon: View {
    private let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isPlaying: Bool) {
        self.isPlaying = isPlaying
    }

    public var body: some View {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
            .frame(width: 16, height: 16)
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
    }
}

public struct PlayPauseLabel: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isPlaying: Bool) {
        self.isPlaying = isPlaying
    }

    public var body: some View {
        let play = String(localized: "Play", bundle: .module)
        let pause = String(localized: "Pause", bundle: .module)
        Label {
            ZStack {
                Text(play).hidden()
                Text(pause).hidden()
                Text(isPlaying ? pause : play)
                    .contentTransition(reduceMotion ? .identity : .interpolate)
            }
        } icon: {
            PlayPauseIcon(isPlaying: isPlaying)
        }
        .animation(reduceMotion ? nil : Motion.quick, value: isPlaying)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPlaying ? pause : play)
    }
}
