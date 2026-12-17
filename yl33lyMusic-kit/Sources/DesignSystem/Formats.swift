import Foundation

public enum Formats {
    public static func decibel(_ value: Float) -> String {
        if abs(value) < 0.05 { return "0 dB" }
        let number = abs(value).formatted(.number.precision(.fractionLength(0...1)))
        return "\(value > 0 ? "+" : "−")\(number) dB"
    }

    public static func totalDuration(seconds: Int) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.days, .hours, .minutes]
        return Duration.seconds(max(seconds, 0)).formatted(.units(allowed: units, width: .wide, maximumUnitCount: 2))
    }

    public static func trackTime(seconds: Int) -> String {
        let seconds = max(seconds, 0)
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    public static func date(_ date: Date?) -> String {
        date?.formatted(date: .numeric, time: .omitted) ?? ""
    }

    public static func size(bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    public static func count(_ value: Int, one: String, many: String) -> String {
        value == 1 ? "1 \(one)" : "\(value.formatted()) \(many)"
    }

    public static func summary(tracks: Int, seconds: Int, bytes: Int) -> String {
        [songCount(tracks), totalDuration(seconds: seconds), size(bytes: bytes)]
            .joined(separator: ", ")
    }

    public static func songCount(_ value: Int) -> String {
        if value == 1 {
            return String(localized: "1 song", bundle: .module)
        }
        let number = value.formatted()
        return String(localized: "\(number) songs", bundle: .module)
    }
}

