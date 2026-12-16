#if os(macOS)
import NaviTunesCore
import Sparkle
import SwiftUI

/// Updates through Sparkle.
///
/// The updater is only active in builds that carry a feed address and the public key
/// (`SUFeedURL` and `SUPublicEDKey` in the Info.plist). The release CI sets both; a local build
/// has neither and therefore never checks for updates.
@Observable
final class AppUpdater {
    static let shared = AppUpdater()

    /// `nil` when this build knows no updates.
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Sparkle is ready for a check (that is, not in the middle of one).
    private(set) var canCheck = false

    var isAvailable: Bool { controller != nil }

    /// Checks regularly in the background; Sparkle remembers the choice itself.
    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    private init() {
        guard Self.isConfigured, AppProfile.name == nil else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = value }
        }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    private static var isConfigured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = (info["SUFeedURL"] as? String) ?? ""
        let key = (info["SUPublicEDKey"] as? String) ?? ""
        return URL(string: feed)?.scheme == "https" && !key.isEmpty
    }
}

/// “Check for Updates…” in the app menu, right below “About NaviTunes”.
struct UpdateCommands: Commands {
    @State private var updater = AppUpdater.shared

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheck)
        }
    }
}
#endif
