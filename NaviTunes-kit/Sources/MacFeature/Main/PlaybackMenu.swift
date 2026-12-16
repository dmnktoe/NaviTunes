#if os(macOS)
import AudioEngine
import NaviTunesCore
import SwiftUI

/// The Controls menu: play, change songs, skip, volume, shuffle and repeat.
/// The shortcuts are the ones from iTunes.
struct PlaybackCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Controls") {
            PlaybackMenuItems(playback: app.session?.playback)

            Divider()

            Button("Go to Current Song") {
                guard let session = app.session, let track = session.playback.track else { return }
                session.playlists.reveal = BrowserSelection(albumID: track.albumID)
                session.playlists.selection = .music
                openWindow(id: "main")
            }
            .keyboardShortcut("l")
            .disabled(app.session?.playback.track == nil)

            Button("Show Lyrics") { openWindow(id: "lyrics") }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(app.session == nil)
        }
    }
}

struct PlaybackMenuItems: View {
    let playback: Playback?

    /// Step when skipping with the keyboard, in seconds.
    private static let seekStep: TimeInterval = 10
    /// Volume step: a tenth of the slider.
    private static let volumeStep = 0.1

    var body: some View {
        let hasTrack = playback?.track != nil

        // The Space bar works everywhere except in text fields; there it types a space.
        Button(playback?.isPlaying == true ? String(localized: "Pause") : String(localized: "Play")) { playback?.togglePlayPause() }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(playback == nil)
        Button("Stop") { playback?.stop() }
            .keyboardShortcut(".")
            .disabled(!hasTrack)

        Divider()

        Button("Next") { playback?.next() }
            .keyboardShortcut(.rightArrow)
            .disabled(!hasTrack)
        Button("Previous") { playback?.previous() }
            .keyboardShortcut(.leftArrow)
            .disabled(!hasTrack)
        Button("Skip Forward 10 Seconds") { seek(by: Self.seekStep) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)
        Button("Skip Back 10 Seconds") { seek(by: -Self.seekStep) }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)

        Divider()

        Button("Increase Volume") { changeVolume(by: Self.volumeStep) }
            .keyboardShortcut(.upArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) >= 1)
        Button("Decrease Volume") { changeVolume(by: -Self.volumeStep) }
            .keyboardShortcut(.downArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) <= 0)

        Divider()

        Toggle("Shuffle", isOn: Binding(
            get: { playback?.isShuffled ?? false },
            set: { playback?.setShuffled($0) }
        ))
        .disabled(playback == nil)

        Picker("Repeat", selection: Binding(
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
        // Stop one second before the end so the song finishes normally.
        let target = min(max(playback.position(at: Date()) + seconds, 0), max(playback.duration - 1, 0))
        playback.seek(to: target)
    }

    private func changeVolume(by amount: Double) {
        guard let playback else { return }
        // Round to whole tenths so that ten steps go exactly from silent to loud.
        playback.setVolume(((playback.volume + amount) * 10).rounded() / 10)
    }
}
#endif
