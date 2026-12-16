import AppKit
import OSLog

/// Sorgt dafür, dass Tasten in Textfeldern das tun, was man dort erwartet.
///
/// Im Menü „Steuerung“ ist die Leertaste das Kürzel für Wiedergabe/Pause, ⌘← und ⌘→ wechseln den Titel,
/// ⌘↑ und ⌘↓ regeln die Lautstärke. Damit das Menü diese Tasten einem Textfeld (Suche, Server-Adresse)
/// nie wegschnappt, gehen sie hier direkt an das Feld, in dem gerade geschrieben wird: die Leertaste
/// schreibt ein Leerzeichen, ⌘ mit Pfeil bewegt den Cursor.
enum SpaceKeyGuard {
    private static var monitor: Any?
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Wiedergabe")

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
                    let name = responder.map { String(describing: type(of: $0)) } ?? "nichts"
                    log.info("Leertaste: kein Textfeld aktiv (\(name, privacy: .public))")
                }
                return event
            }
            if isSpace, AppProfile.logsAudio { log.info("Leertaste geht ans Textfeld") }
            text.keyDown(with: event)
            return nil
        }
    }
}
