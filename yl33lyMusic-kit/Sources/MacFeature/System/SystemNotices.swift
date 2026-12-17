#if os(macOS)
import AppKit
import ImageIO
import LibraryStore
import OSLog
import UniformTypeIdentifiers
@preconcurrency import UserNotifications
import yl33lyMusicCore

final class SystemNotices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SystemNotices()

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Notices")
    private nonisolated static let actionKey = "action"
    private nonisolated static let performIdentifier = "perform"
    private nonisolated static let songIdentifier = "song"
    private nonisolated static let nextSongIdentifier = "nextSong"

    private weak var notices: NoticeCenter?
    private var authorization: UNAuthorizationStatus = .notDetermined
    private var songWatch: Task<Void, Never>?
    private var announcedTrackID: String?

    func install(on app: AppModel) {
        guard notices !== app.notices else { return }
        notices = app.notices
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(Set(Self.categories))
        app.notices.externalDelivery = { [weak self] notice in self?.deliver(notice) ?? false }
        Task { authorization = await center.notificationSettings().authorizationStatus }
        songWatch?.cancel()
        songWatch = Task { [weak self, weak app] in
            let songs = Observations {
                (track: app?.session?.playback.track, isPlaying: app?.session?.playback.status == .playing)
            }
            for await song in songs {
                guard let self, let app else { return }
                songChanged(to: song.track, isPlaying: song.isPlaying, in: app)
            }
        }
    }

    private func deliver(_ notice: Notice) -> Bool {
        guard !NSApp.isActive, notice.isWorthSystemNotification,
              AppProfile.defaults.bool(forKey: SettingsKey.backgroundNotifications),
              authorization != .denied
        else { return false }
        Task { await send(notice) }
        return true
    }

    private func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if authorization == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                authorization = await center.notificationSettings().authorizationStatus
            } catch {
                Self.log.error("Notification permission not requested: \(String(describing: error), privacy: .public)")
                authorization = .denied
            }
        }
        return authorization == .authorized || authorization == .provisional
    }

    private func send(_ notice: Notice) async {
        let center = UNUserNotificationCenter.current()
        guard await authorize() else {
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

    // MARK: - Song changes

    private func songChanged(to track: TrackRow?, isPlaying: Bool, in app: AppModel) {
        guard let track else {
            announcedTrackID = nil
            return
        }
        guard isPlaying, track.id != announcedTrackID else { return }
        announcedTrackID = track.id
        guard !NSApp.isActive, AppProfile.defaults.bool(forKey: SettingsKey.songNotifications),
              authorization != .denied, let covers = app.session?.covers
        else { return }
        Task { await announce(track, covers: covers) }
    }

    private func announce(_ track: TrackRow, covers: CoverArtCache) async {
        guard await authorize() else { return }
        let content = UNMutableNotificationContent()
        content.title = track.title
        content.subtitle = track.artist
        content.body = track.album
        content.categoryIdentifier = Self.songIdentifier
        content.threadIdentifier = Self.songIdentifier
        if let cover = track.coverArt, let attachment = await Self.attachment(cover: cover, covers: covers) {
            content.attachments = [attachment]
        }
        guard announcedTrackID == track.id, !NSApp.isActive else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [Self.songIdentifier])
        do {
            try await center.add(UNNotificationRequest(identifier: Self.songIdentifier, content: content, trigger: nil))
        } catch {
            Self.log.error("Song notification not sent: \(String(describing: error), privacy: .public)")
        }
    }

    private static func attachment(cover: String, covers: CoverArtCache) async -> UNNotificationAttachment? {
        guard let data = try? await covers.data(id: cover, size: .grid),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
              let fileExtension = type.preferredFilenameExtension
        else { return nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(fileExtension)")
        do {
            try data.write(to: file)
            return try UNNotificationAttachment(identifier: "cover", url: file)
        } catch {
            log.error("Cover not attached: \(String(describing: error), privacy: .public)")
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }

    // MARK: - Categories

    private static var categories: [UNNotificationCategory] {
        let notices = [Notice.Action.retrySync, .signIn].map { action in
            UNNotificationCategory(
                identifier: category(for: action),
                actions: [UNNotificationAction(identifier: performIdentifier, title: action.title, options: [.foreground])],
                intentIdentifiers: []
            )
        }
        let song = UNNotificationCategory(
            identifier: songIdentifier,
            actions: [UNNotificationAction(identifier: nextSongIdentifier, title: String(localized: "Next Song"), options: [])],
            intentIdentifiers: []
        )
        return notices + [song]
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
        if response.actionIdentifier == Self.nextSongIdentifier {
            await MainActor.run { AppDelegate.model?.session?.playback.next() }
            return
        }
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
