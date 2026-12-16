#if os(iOS)
import BackgroundTasks
import Foundation
import NaviTunesCore
import OSLog
import UIKit

/// Background app refresh: while the app is in the background, the system occasionally lets it
/// sync the library and send the scrobble backlog (`BGAppRefreshTask`, about 30 seconds).
enum BackgroundRefresh {
    /// Listed under `BGTaskSchedulerPermittedIdentifiers` in Info.plist.
    static let identifier = "local.navitunes.NaviTunes.refresh"
    private static let interval: TimeInterval = 30 * 60
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "BackgroundRefresh")

    /// Asks for the next run. The system decides when it actually happens.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            log.error("Background refresh couldn't be scheduled: \(String(describing: error), privacy: .public)")
        }
    }

    /// One run: an incremental sync, which also sends pending scrobbles once the server answers.
    static func run(app: AppModel) async {
        schedule()
        if app.session == nil {
            // The password is in the keychain, which stays closed while the device is locked;
            // starting without it would ask for the sign-in again.
            guard UIApplication.shared.isProtectedDataAvailable else { return }
            await app.start()
        }
        guard app.session != nil else { return }
        log.info("Background refresh")
        await app.refreshInBackground()
    }
}
#endif
