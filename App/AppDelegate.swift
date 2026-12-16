import AppKit

/// Was SwiftUI nicht selbst anbietet: Die App läuft weiter, wenn das Hauptfenster zu ist (die Musik spielt
/// wie bei iTunes weiter), und das Dock-Symbol bekommt ein Menü mit der Steuerung.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Setzt die App beim Start; der Delegate entsteht vor dem Modell.
    static weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Wurde die App im Mini-Player-Modus hart beendet (Absturz, „Sofort beenden“), merkt sich macOS das
    /// Hauptfenster als geschlossen und startet die App ganz ohne Fenster. Das Hauptfenster meldet die App
    /// aber an, also kommt es dann von hier.
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let hasMain = NSApp.windows.contains { $0.identifier?.rawValue == "main" }
            if !hasMain { WindowState.shared.openMainWindow?() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        WindowState.shared.isTerminating = true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let playback = Self.model?.session?.playback else { return nil }
        let menu = NSMenu()
        if let track = playback.track {
            let title = NSMenuItem(title: track.title, action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            if !track.artist.isEmpty {
                let artist = NSMenuItem(title: track.artist, action: nil, keyEquivalent: "")
                artist.isEnabled = false
                artist.indentationLevel = 1
                menu.addItem(artist)
            }
            menu.addItem(.separator())
        }
        menu.addItem(ActionMenuItem(playback.isPlaying ? "Pause" : "Wiedergabe") { playback.togglePlayPause() })
        let next = ActionMenuItem("Nächster Titel") { playback.next() }
        let previous = ActionMenuItem("Vorheriger Titel") { playback.previous() }
        next.isEnabled = playback.track != nil
        previous.isEnabled = playback.track != nil
        menu.addItem(next)
        menu.addItem(previous)
        menu.autoenablesItems = false
        return menu
    }
}
