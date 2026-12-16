import Sparkle
import SwiftUI

/// Updates über Sparkle.
///
/// Aktiv ist der Updater nur in Builds, die eine Feed-Adresse und den öffentlichen Schlüssel mitbringen
/// (`SUFeedURL` und `SUPublicEDKey` in der Info.plist). Die Release-CI setzt beide; ein lokaler Build
/// hat sie nicht und sucht darum nie nach Updates.
@Observable
final class AppUpdater {
    static let shared = AppUpdater()

    /// `nil`, wenn dieser Build keine Updates kennt.
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Sparkle ist bereit für eine Suche (also nicht gerade mitten in einer).
    private(set) var canCheck = false

    var isAvailable: Bool { controller != nil }

    /// Sucht regelmäßig im Hintergrund; Sparkle merkt sich die Wahl selbst.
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

/// „Nach Updates suchen …“ im App-Menü, direkt unter „Über NaviTunes“.
struct UpdateCommands: Commands {
    @State private var updater = AppUpdater.shared

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Nach Updates suchen …") { updater.checkForUpdates() }
                .disabled(!updater.canCheck)
        }
    }
}
