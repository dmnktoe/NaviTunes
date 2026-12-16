import Foundation

/// Decides when the output may start playing what has been handed to it.
///
/// At the start and after a seek it starts as soon as there is anything to play. Once it has run dry (the
/// network was too slow), it waits until a reasonable amount is buffered again, or until the rest of the
/// song is all there: starting again at the first sliver would only run dry again right away, which stutters.
struct StartGate: Sendable, Equatable {
    /// After running dry, this much audio must be ready before playback continues.
    static let rebufferSeconds: TimeInterval = 2

    let threshold: TimeInterval
    /// The output ran dry and hasn't started again since.
    private(set) var isRebuffering = false

    init(threshold: TimeInterval = StartGate.rebufferSeconds) {
        self.threshold = threshold
    }

    mutating func ranDry() {
        isRebuffering = true
    }

    /// Whether the output may start now. Once it says yes, the next start after running dry waits again.
    /// - Parameters:
    ///   - queued: seconds handed to the output and not played yet.
    ///   - ahead: seconds decoded and waiting to be handed over.
    ///   - isComplete: the song has been decoded to its end; nothing more is coming.
    mutating func allowsStart(queued: TimeInterval, ahead: TimeInterval, isComplete: Bool) -> Bool {
        guard queued > 0 else { return false }
        if isRebuffering, !isComplete, queued + ahead < threshold { return false }
        isRebuffering = false
        return true
    }
}
