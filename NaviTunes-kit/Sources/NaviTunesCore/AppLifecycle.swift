#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum AppLifecycle {
    static var suspendNotification: Notification.Name {
        #if os(macOS)
        NSApplication.willTerminateNotification
        #else
        UIApplication.didEnterBackgroundNotification
        #endif
    }
}

