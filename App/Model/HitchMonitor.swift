import Foundation
import OSLog

/// Meldet im Log, wenn die Oberfläche hängt (nur Debug-Builds, mit `NAVITUNES_HITCH_LOG=1` oder Vorführdaten).
///
/// Ein Hintergrund-Thread schickt alle 50 ms eine Kleinigkeit an den Hauptthread und misst, wie lange
/// sie dort warten muss. So zeigt sich beim Prüfen großer Mediatheken, ob Sortieren, Suchen oder
/// Scrollen die Oberfläche blockieren.
enum HitchMonitor {
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Hänger")

    static func startIfRequested() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        guard environment["NAVITUNES_HITCH_LOG"] != nil || AppProfile.demoTrackCount != nil else { return }
        let thread = Thread {
            let clock = ContinuousClock()
            while true {
                let sent = clock.now
                let done = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { done.signal() }
                done.wait()
                let waited = clock.now - sent
                let milliseconds = Int(waited.components.seconds) * 1000 + Int(waited.components.attoseconds / 1_000_000_000_000_000)
                if milliseconds >= 100 {
                    log.info("Hauptthread blockiert: \(milliseconds) ms")
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        thread.name = "HitchMonitor"
        thread.qualityOfService = .userInteractive
        thread.start()
        #endif
    }
}
