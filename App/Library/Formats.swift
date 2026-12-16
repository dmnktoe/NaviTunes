import Foundation

/// Einheitliche Schreibweisen für Dauer, Größe und Anzahl.
enum Formats {
    /// „+3,5 dB“, „0 dB“, „−12 dB“.
    static func decibel(_ value: Float) -> String {
        if abs(value) < 0.05 { return "0 dB" }
        let number = abs(value).formatted(.number.precision(.fractionLength(0...1)))
        return "\(value > 0 ? "+" : "−")\(number) dB"
    }

    /// Gesamtdauer in Worten, z. B. „4 Minuten“ oder „2 Tage, 3 Stunden“.
    static func totalDuration(seconds: Int) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.days, .hours, .minutes]
        return Duration.seconds(max(seconds, 0)).formatted(.units(allowed: units, width: .wide, maximumUnitCount: 2))
    }

    /// Dauer eines Titels, z. B. „3:07“ oder „1:02:45“.
    static func trackTime(seconds: Int) -> String {
        let seconds = max(seconds, 0)
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// Datum in Kurzform, z. B. „11.12.26“; leer, wenn unbekannt.
    static func date(_ date: Date?) -> String {
        date?.formatted(date: .numeric, time: .omitted) ?? ""
    }

    static func size(bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    static func count(_ value: Int, one: String, many: String) -> String {
        value == 1 ? "1 \(one)" : "\(value.formatted()) \(many)"
    }

    /// Statuszeile wie in iTunes: „30 Titel, 4 Minuten, 7 MB“.
    static func summary(tracks: Int, seconds: Int, bytes: Int) -> String {
        [count(tracks, one: "Titel", many: "Titel"), totalDuration(seconds: seconds), size(bytes: bytes)]
            .joined(separator: ", ")
    }
}
