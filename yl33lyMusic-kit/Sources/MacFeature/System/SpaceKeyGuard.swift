#if os(macOS)
import AppKit
import yl33lyMusicCore

enum SpaceKeyGuard {
    private static var monitor: Any?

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
            if let text = window?.firstResponder as? NSText, text.isEditable {
                text.keyDown(with: event)
                return nil
            }
            guard isSpace, !event.modifierFlags.contains(.shift), NSApp.modalWindow == nil,
                  window?.attachedSheet == nil, let session = AppDelegate.model?.session else { return event }
            if !event.isARepeat { session.togglePlayback() }
            return nil
        }
    }
}

extension AppModel.Session {
    func togglePlayback() {
        if radio.station != nil {
            radio.togglePlayPause()
        } else {
            playback.togglePlayPause()
        }
    }
}
#endif
