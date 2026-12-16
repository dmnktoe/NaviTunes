#if os(iOS)
import BackgroundTasks
import Foundation
import NaviTunesCore
import OSLog
import UIKit

enum BackgroundRefresh {
    static let identifier = "dev.yl33ly.NaviTunes.refresh"
    private static let interval: TimeInterval = 30 * 60
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "BackgroundRefresh")

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            log.error("Background refresh couldn't be scheduled: \(String(describing: error), privacy: .public)")
        }
    }

    static func run(app: AppModel) async {
        schedule()
        if app.session == nil {
            guard UIApplication.shared.isProtectedDataAvailable else { return }
            await app.start()
        }
        guard app.session != nil else { return }
        log.info("Background refresh")
        await app.refreshInBackground()
    }
}
#endif

