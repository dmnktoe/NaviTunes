import Foundation

public struct PositionAnchor: Sendable, Equatable {
    public var position: TimeInterval
    public var date: Date
    public var rate: Double

    public init(position: TimeInterval, date: Date, rate: Double) {
        self.position = position
        self.date = date
        self.rate = rate
    }

    public static let zero = PositionAnchor(position: 0, date: .distantPast, rate: 0)

    public func position(at date: Date) -> TimeInterval {
        position + max(0, date.timeIntervalSince(self.date)) * rate
    }

    public func position(at date: Date, duration: TimeInterval) -> TimeInterval {
        let value = max(0, position(at: date))
        return duration > 0 ? min(value, duration) : value
    }

    public func drift(from actual: TimeInterval, at date: Date) -> TimeInterval {
        abs(position(at: date) - actual)
    }

    public func needsUpdate(actual: TimeInterval, rate: Double, at date: Date, tolerance: TimeInterval) -> Bool {
        rate != self.rate || drift(from: actual, at: date) > tolerance
    }
}

