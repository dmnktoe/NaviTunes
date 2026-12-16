#if os(macOS)
import AppKit
import NaviTunesCore

/// What SwiftUI does not offer itself: the app keeps running when the main window is closed (the music
/// keeps playing, as in iTunes), and the Dock icon gets a menu with the controls. The app target
/// installs it with `@NSApplicationDelegateAdaptor`.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the main window when it first appears; the delegate is created before the model.
    static weak var model: AppModel?

    override public init() {
        super.init()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// If the app was killed in MiniPlayer mode (crash, Force Quit), macOS remembers the main window as
    /// closed and launches the app without any window. The app does register the main window, though,
    /// so in that case it is opened from here.
    public func applicationDidFinishLaunching(_ notification: Notification) {
        HitchMonitor.startIfRequested()
        SpaceKeyGuard.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let hasMain = NSApp.windows.contains { $0.identifier?.rawValue == "main" }
            if !hasMain { WindowState.shared.openMainWindow?() }
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        WindowState.shared.isTerminating = true
    }

    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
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
        let playTitle = playback.isPlaying ? String(localized: "Pause") : String(localized: "Play")
        menu.addItem(ActionMenuItem(playTitle) { playback.togglePlayPause() })
        let next = ActionMenuItem(String(localized: "Next")) { playback.next() }
        let previous = ActionMenuItem(String(localized: "Previous")) { playback.previous() }
        next.isEnabled = playback.track != nil
        previous.isEnabled = playback.track != nil
        menu.addItem(next)
        menu.addItem(previous)
        menu.autoenablesItems = false
        return menu
    }
}
#endif
