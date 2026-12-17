#if os(macOS)
import AppKit
import Yl33lyMusicCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var model: AppModel?

    override public init() {
        super.init()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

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

