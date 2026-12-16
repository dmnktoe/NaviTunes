#if os(macOS)
import Foundation
import NaviTunesCore
import OSLog

enum HitchMonitor {
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Hitches")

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
                    log.info("Main thread blocked: \(milliseconds) ms")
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
#endif

