import Foundation

/// The playback position as a point on a line: where playback stood at a moment, and how fast it moves
/// from there (1 while playing, 0 while paused or loading).
///
/// Views compute the position for any moment from it, so it only needs to change on play, pause, seek,
/// a new track, or when it drifts away from what the player really reports.
public struct PositionAnchor: Sendable, Equatable {
    /// Seconds since the start of the track at `date`.
    public var position: TimeInterval
    public var date: Date
    /// Seconds of the track per second of wall time.
    public var rate: Double

    public init(position: TimeInterval, date: Date, rate: Double) {
        self.position = position
        self.date = date
        self.rate = rate
    }

    /// At the start of nothing, standing still.
    public static let zero = PositionAnchor(position: 0, date: .distantPast, rate: 0)

    /// The position at a moment. Before the anchor's date it doesn't run backwards.
    public func position(at date: Date) -> TimeInterval {
        position + max(0, date.timeIntervalSince(self.date)) * rate
    }

    /// The position at a moment, not beyond the end of the track (`duration` 0 means unknown).
    public func position(at date: Date, duration: TimeInterval) -> TimeInterval {
        let value = max(0, position(at: date))
        return duration > 0 ? min(value, duration) : value
    }

    /// How far the anchor is from the position the player reports for that moment.
    public func drift(from actual: TimeInterval, at date: Date) -> TimeInterval {
        abs(position(at: date) - actual)
    }

    /// `true` if the anchor no longer describes the player: another rate, or more than `tolerance` apart.
    public func needsUpdate(actual: TimeInterval, rate: Double, at date: Date, tolerance: TimeInterval) -> Bool {
        rate != self.rate || drift(from: actual, at: date) > tolerance
    }
}
