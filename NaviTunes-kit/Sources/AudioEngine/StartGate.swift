import Foundation

struct StartGate: Sendable, Equatable {
    static let rebufferSeconds: TimeInterval = 2

    let threshold: TimeInterval
    private(set) var isRebuffering = false

    init(threshold: TimeInterval = StartGate.rebufferSeconds) {
        self.threshold = threshold
    }

    mutating func ranDry() {
        isRebuffering = true
    }

    mutating func allowsStart(queued: TimeInterval, ahead: TimeInterval, isComplete: Bool) -> Bool {
        guard queued > 0 else { return false }
        if isRebuffering, !isComplete, queued + ahead < threshold { return false }
        isRebuffering = false
        return true
    }
}

