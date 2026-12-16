#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Moments of the app's life the shared model reacts to.
enum AppLifecycle {
    /// The app quits (Mac) or goes to the background (iOS, where it may then end without notice).
    /// Both are posted on the main thread, and the app goes on only after the observers ran.
    static var suspendNotification: Notification.Name {
        #if os(macOS)
        NSApplication.willTerminateNotification
        #else
        UIApplication.didEnterBackgroundNotification
        #endif
    }
}
