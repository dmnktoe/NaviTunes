#if os(macOS)
import AppKit
import NaviTunesCore
import OSLog

/// Makes keys in text fields do what people expect there.
///
/// In the Controls menu, the Space bar is the shortcut for Play/Pause, ⌘← and ⌘→ change the song,
/// ⌘↑ and ⌘↓ change the volume. So that the menu never takes these keys away from a text field (search,
/// server address), they go straight to the field being edited: the Space bar types a space,
/// ⌘ with an arrow moves the cursor.
enum SpaceKeyGuard {
    private static var monitor: Any?
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playback")

    private static let space: UInt16 = 49
    private static let arrows: Set<UInt16> = [123, 124, 125, 126]

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .option, .control])
            let isSpace = event.keyCode == space && modifiers.isEmpty
            let isCursorMove = arrows.contains(event.keyCode) && modifiers == .command
            guard isSpace || isCursorMove else { return event }
            let window = event.window ?? NSApp.keyWindow ?? NSApp.mainWindow
            let responder = window?.firstResponder
            guard let text = responder as? NSText, text.isEditable else {
                if isSpace, AppProfile.logsAudio {
                    let name = responder.map { String(describing: type(of: $0)) } ?? "nothing"
                    log.info("Space bar: no text field active (\(name, privacy: .public))")
                }
                return event
            }
            if isSpace, AppProfile.logsAudio { log.info("Space bar goes to the text field") }
            text.keyDown(with: event)
            return nil
        }
    }
}
#endif
