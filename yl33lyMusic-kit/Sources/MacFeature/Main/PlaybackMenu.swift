#if os(macOS)
import AudioEngine
import yl33lyMusicCore
import SwiftUI

struct PlaybackCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Controls") {
            PlaybackMenuItems(playback: app.session?.playback, radio: app.session?.radio)
                .labelStyle(.titleAndIcon)

            Divider()

            Button("Go to Current Song", systemImage: "music.note") {
                guard let session = app.session, let track = session.playback.track else { return }
                session.playlists.reveal = BrowserSelection(albumID: track.albumID)
                session.playlists.selection = .music
                openWindow(id: "main")
            }
            .labelStyle(.titleAndIcon)
            .keyboardShortcut("l")
            .disabled(app.session?.playback.track == nil)

            Button("Show Lyrics", systemImage: "quote.bubble") { openWindow(id: "lyrics") }
                .labelStyle(.titleAndIcon)
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(app.session == nil)
        }
    }
}

struct PlaybackMenuItems: View {
    let playback: Playback?
    var radio: RadioPlayer?

    private static let seekStep: TimeInterval = 10
    private static let volumeStep = 0.1

    var body: some View {
        let hasTrack = playback?.track != nil

        let isPlaying = radio?.station != nil ? radio?.isPlaying == true : playback?.isPlaying == true
        Button(
            isPlaying ? String(localized: "Pause") : String(localized: "Play"),
            systemImage: isPlaying ? "pause.fill" : "play.fill"
        ) {
            if let radio, radio.station != nil { radio.togglePlayPause() } else { playback?.togglePlayPause() }
        }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(playback == nil)
        Button("Stop", systemImage: "stop.fill") { playback?.stop() }
            .keyboardShortcut(".")
            .disabled(!hasTrack)

        Divider()

        Button("Next", systemImage: "forward.end.fill") { playback?.next() }
            .keyboardShortcut(.rightArrow)
            .disabled(!hasTrack)
        Button("Previous", systemImage: "backward.end.fill") { playback?.previousTrackOrRestart() }
            .keyboardShortcut(.leftArrow)
            .disabled(!hasTrack)
        Button("Skip Forward 10 Seconds", systemImage: "goforward.10") { seek(by: Self.seekStep) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)
        Button("Skip Back 10 Seconds", systemImage: "gobackward.10") { seek(by: -Self.seekStep) }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)

        Divider()

        Button("Increase Volume", systemImage: "speaker.wave.3.fill") { changeVolume(by: Self.volumeStep) }
            .keyboardShortcut(.upArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) >= 1)
        Button("Decrease Volume", systemImage: "speaker.wave.1.fill") { changeVolume(by: -Self.volumeStep) }
            .keyboardShortcut(.downArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) <= 0)

        Divider()

        Toggle("Shuffle", systemImage: "shuffle", isOn: Binding(
            get: { playback?.isShuffled ?? false },
            set: { playback?.setShuffled($0) }
        ))
        .disabled(playback == nil)

        Picker("Repeat", systemImage: "repeat", selection: Binding(
            get: { playback?.repeatMode ?? .off },
            set: { playback?.setRepeatMode($0) }
        )) {
            Text("Off").tag(Playback.Queue.RepeatMode.off)
            Text("All").tag(Playback.Queue.RepeatMode.all)
            Text("One").tag(Playback.Queue.RepeatMode.one)
        }
        .disabled(playback == nil)
    }

    private func seek(by seconds: TimeInterval) {
        guard let playback, playback.track != nil else { return }
        let target = min(max(playback.position(at: Date()) + seconds, 0), max(playback.duration - 1, 0))
        playback.seek(to: target)
    }

    private func changeVolume(by amount: Double) {
        guard let playback else { return }
        playback.setVolume(((playback.volume + amount) * 10).rounded() / 10)
    }
}
#endif

