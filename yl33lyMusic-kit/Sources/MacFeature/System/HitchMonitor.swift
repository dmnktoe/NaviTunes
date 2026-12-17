#if os(macOS)
import AppKit
import yl33lyMusicCore
import OSLog
import QuartzCore

enum HitchMonitor {
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Hitches")

    static func startIfRequested() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        guard environment["YL33LY_MUSIC_HITCH_LOG"] != nil || AppProfile.demoTrackCount != nil else { return }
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
        FramePacer.shared.start()
        #endif
    }
}

final class FramePacer: NSObject {
    static let shared = FramePacer()

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "FramePacing")
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var second: CFTimeInterval = 0
    private var frames = 0
    private var late = 0
    private var worst: CFTimeInterval = 0

    func start() {
        guard link == nil, let screen = NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        defer { last = now }
        guard last > 0 else {
            second = now
            return
        }
        let gap = now - last
        frames += 1
        if gap > link.duration * 1.6 { late += 1 }
        worst = max(worst, gap)
        guard now - second >= 1 else { return }
        if late > 0 {
            Self.log.info("Frame pacing: \(self.frames) frames, \(self.late) late, longest gap \(Int(self.worst * 1000)) ms")
        }
        second = now
        frames = 0
        late = 0
        worst = 0
    }
}
#endif

