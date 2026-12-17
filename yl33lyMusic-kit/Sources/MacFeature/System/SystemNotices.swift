#if os(macOS)
import AppKit
import OSLog
@preconcurrency import UserNotifications
import yl33lyMusicCore

final class SystemNotices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SystemNotices()

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Notices")
    private nonisolated static let actionKey = "action"
    private nonisolated static let performIdentifier = "perform"

    private weak var notices: NoticeCenter?
    private var authorization: UNAuthorizationStatus = .notDetermined

    func install(on notices: NoticeCenter) {
        guard self.notices !== notices else { return }
        self.notices = notices
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(Set(Self.categories))
        notices.externalDelivery = { [weak self] notice in self?.deliver(notice) ?? false }
        Task { authorization = await center.notificationSettings().authorizationStatus }
    }

    private func deliver(_ notice: Notice) -> Bool {
        guard !NSApp.isActive, notice.isWorthSystemNotification,
              AppProfile.defaults.bool(forKey: SettingsKey.backgroundNotifications),
              authorization != .denied
        else { return false }
        Task { await send(notice) }
        return true
    }

    private func send(_ notice: Notice) async {
        let center = UNUserNotificationCenter.current()
        if authorization == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                Self.log.error("Notification permission not requested: \(String(describing: error), privacy: .public)")
            }
            authorization = await center.notificationSettings().authorizationStatus
        }
        guard authorization == .authorized || authorization == .provisional else {
            notices?.post(notice)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.message
        content.sound = notice.severity == .error ? .default : nil
        content.threadIdentifier = "\(notice.key)"
        if let action = notice.action, let data = try? JSONEncoder().encode(action) {
            content.categoryIdentifier = Self.category(for: action)
            content.userInfo = [Self.actionKey: data]
        }
        let request = UNNotificationRequest(identifier: "\(notice.key)", content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            Self.log.error("Notification not sent: \(String(describing: error), privacy: .public)")
        }
    }

    private static var categories: [UNNotificationCategory] {
        [Notice.Action.retrySync, .signIn].map { action in
            UNNotificationCategory(
                identifier: category(for: action),
                actions: [UNNotificationAction(identifier: performIdentifier, title: action.title, options: [.foreground])],
                intentIdentifiers: []
            )
        }
    }

    private static func category(for action: Notice.Action) -> String {
        switch action {
        case .retrySync, .retryStation: "notice.retry"
        case .signIn: "notice.signIn"
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        []
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let data = response.notification.request.content.userInfo[Self.actionKey] as? Data
        let action = data.flatMap { try? JSONDecoder().decode(Notice.Action.self, from: $0) }
        let wantsAction = response.actionIdentifier == Self.performIdentifier
            || (response.actionIdentifier == UNNotificationDefaultActionIdentifier && action == .signIn)
        await MainActor.run {
            NSApp.activate()
            WindowState.shared.openMainWindow?()
            if wantsAction, let action { notices?.perform(action) }
        }
    }
}
#endif
