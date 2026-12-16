import AudioEngine
import SwiftUI

/// Das Menü „Steuerung“: Wiedergabe, Titelwechsel, Spulen, Lautstärke, Zufall und Wiederholen.
/// Die Kürzel sind die von iTunes.
struct PlaybackCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Steuerung") {
            PlaybackMenuItems(playback: app.session?.playback)

            Divider()

            Button("Zum laufenden Titel") {
                guard let session = app.session, let track = session.playback.track else { return }
                session.playlists.reveal = BrowserSelection(albumID: track.albumID)
                session.playlists.selection = .music
                openWindow(id: "main")
            }
            .keyboardShortcut("l")
            .disabled(app.session?.playback.track == nil)
        }
    }
}

struct PlaybackMenuItems: View {
    let playback: Playback?

    /// Schrittweite beim Spulen per Tastatur, in Sekunden.
    private static let seekStep: TimeInterval = 10
    /// Schrittweite der Lautstärke: ein Zehntel des Reglers.
    private static let volumeStep = 0.1

    var body: some View {
        let hasTrack = playback?.track != nil

        // Die Leertaste gilt überall außer in Textfeldern; dort schreibt sie ein Leerzeichen.
        Button(playback?.isPlaying == true ? "Pause" : "Wiedergabe") { playback?.togglePlayPause() }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(playback == nil)
        Button("Stopp") { playback?.stop() }
            .keyboardShortcut(".")
            .disabled(!hasTrack)

        Divider()

        Button("Nächster Titel") { playback?.next() }
            .keyboardShortcut(.rightArrow)
            .disabled(!hasTrack)
        Button("Vorheriger Titel") { playback?.previous() }
            .keyboardShortcut(.leftArrow)
            .disabled(!hasTrack)
        Button("10 Sekunden vor") { seek(by: Self.seekStep) }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)
        Button("10 Sekunden zurück") { seek(by: -Self.seekStep) }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .disabled(!hasTrack)

        Divider()

        Button("Lauter") { changeVolume(by: Self.volumeStep) }
            .keyboardShortcut(.upArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) >= 1)
        Button("Leiser") { changeVolume(by: -Self.volumeStep) }
            .keyboardShortcut(.downArrow)
            .disabled(playback == nil || (playback?.volume ?? 0) <= 0)

        Divider()

        Toggle("Zufällige Wiedergabe", isOn: Binding(
            get: { playback?.isShuffled ?? false },
            set: { playback?.setShuffled($0) }
        ))
        .disabled(playback == nil)

        Picker("Wiederholen", selection: Binding(
            get: { playback?.repeatMode ?? .off },
            set: { playback?.setRepeatMode($0) }
        )) {
            Text("Aus").tag(Playback.Queue.RepeatMode.off)
            Text("Alle").tag(Playback.Queue.RepeatMode.all)
            Text("Titel").tag(Playback.Queue.RepeatMode.one)
        }
        .disabled(playback == nil)
    }

    private func seek(by seconds: TimeInterval) {
        guard let playback, playback.track != nil else { return }
        // Kurz vor dem Ende bleibt eine Sekunde, damit der Titel regulär zu Ende läuft.
        let target = min(max(playback.position + seconds, 0), max(playback.duration - 1, 0))
        playback.seek(to: target)
    }

    private func changeVolume(by amount: Double) {
        guard let playback else { return }
        // Auf ganze Zehntel, damit zehn Schritte genau von leise bis laut reichen.
        playback.setVolume(((playback.volume + amount) * 10).rounded() / 10)
    }
}
