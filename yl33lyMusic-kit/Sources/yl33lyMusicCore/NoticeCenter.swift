import Foundation
import Observation

@Observable
public final class NoticeCenter {
    public struct Entry: Identifiable, Equatable {
        public let id: Int
        public var notice: Notice
        public var revision: Int
    }

    public nonisolated struct Timing: Sendable {
        public var duration: @Sendable (Notice) -> Duration?
        public var gap: Duration

        public init(duration: @escaping @Sendable (Notice) -> Duration?, gap: Duration) {
            self.duration = duration
            self.gap = gap
        }

        public static let standard = Timing(duration: Timing.reading, gap: .milliseconds(420))
        public static let manual = Timing(duration: { _ in nil }, gap: .zero)

        public static func reading(_ notice: Notice) -> Duration {
            let base: Duration = switch notice.severity {
            case .info, .success: .seconds(2.6)
            case .warning: .seconds(4.5)
            case .error: .seconds(6)
            }
            return notice.action == nil ? base : base + .seconds(2)
        }
    }

    public static let queueLimit = 4

    public private(set) var current: Entry?
    public private(set) var pending: [Entry] = []
    public var pendingAction: Notice.Action?
    public var readingScale = 1.0 {
        didSet { if readingScale != oldValue { restartTimer() } }
    }

    @ObservationIgnored public var handler: ((Notice.Action) -> Bool)?
    @ObservationIgnored public var externalDelivery: ((Notice) -> Bool)?

    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var holds = 0
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var promotion: Task<Void, Never>?

    public init(timing: Timing = .standard) {
        self.timing = timing
    }

    public var isHeld: Bool { holds > 0 }

    public func post(_ notice: Notice) {
        if externalDelivery?(notice) == true { return }
        if var entry = current, entry.notice.key == notice.key {
            entry.notice = notice
            entry.revision += 1
            current = entry
            restartTimer()
            return
        }
        if let index = pending.firstIndex(where: { $0.notice.key == notice.key }) {
            pending[index].notice = notice
            pending[index].revision += 1
            return
        }
        serial += 1
        let entry = Entry(id: serial, notice: notice, revision: 0)
        let position = pending.firstIndex { $0.notice.severity < notice.severity } ?? pending.endIndex
        pending.insert(entry, at: position)
        if pending.count > Self.queueLimit, let dropped = droppable() {
            pending.remove(at: dropped)
        }
        if current == nil, promotion == nil { promote() }
    }

    public func dismiss() {
        guard current != nil else { return }
        timer?.cancel()
        timer = nil
        current = nil
        scheduleNext()
    }

    public func dismiss(id: Entry.ID) {
        if current?.id == id {
            dismiss()
        } else {
            pending.removeAll { $0.id == id }
        }
    }

    public func dismissAll() {
        pending.removeAll()
        promotion?.cancel()
        promotion = nil
        timer?.cancel()
        timer = nil
        current = nil
    }

    public func perform(_ action: Notice.Action) {
        dismiss()
        if handler?(action) == true { return }
        pendingAction = action
    }

    public func hold() {
        holds += 1
        timer?.cancel()
        timer = nil
    }

    public func release() {
        guard holds > 0 else { return }
        holds -= 1
        if holds == 0 { restartTimer() }
    }

    private func droppable() -> Int? {
        pending.lastIndex { $0.notice.severity < .warning } ?? pending.indices.last
    }

    private func scheduleNext() {
        guard !pending.isEmpty, promotion == nil else { return }
        if timing.gap == .zero {
            promote()
            return
        }
        let gap = timing.gap
        promotion = Task { [weak self] in
            try? await Task.sleep(for: gap)
            guard let self, !Task.isCancelled else { return }
            self.promotion = nil
            if self.current == nil { self.promote() }
        }
    }

    private func promote() {
        guard current == nil, !pending.isEmpty else { return }
        current = pending.removeFirst()
        restartTimer()
    }

    private func restartTimer() {
        timer?.cancel()
        timer = nil
        guard holds == 0, let entry = current, let duration = timing.duration(entry.notice) else { return }
        let scaled = duration * max(readingScale, 1)
        let id = entry.id
        let revision = entry.revision
        timer = Task { [weak self] in
            try? await Task.sleep(for: scaled)
            guard let self, !Task.isCancelled else { return }
            if self.current?.id == id, self.current?.revision == revision { self.dismiss() }
        }
    }
}
