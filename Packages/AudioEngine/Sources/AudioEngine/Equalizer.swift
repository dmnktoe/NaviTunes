@preconcurrency import AVFoundation
import Foundation

/// Einstellungen des Equalizers: zehn Bänder und ein Vorverstärker, wie in iTunes.
public struct Equalizer: Sendable, Equatable, Codable {
    /// Mittenfrequenzen der Bänder in Hertz.
    public static let frequencies: [Float] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    /// Regelbereich je Band und für den Vorverstärker in Dezibel.
    public static let range: ClosedRange<Float> = -12...12

    public var isEnabled: Bool
    /// Vorverstärkung in Dezibel.
    public var preamp: Float
    /// Anhebung je Band in Dezibel, in der Reihenfolge von `frequencies`.
    public var bands: [Float]

    public init(isEnabled: Bool = false, preamp: Float = 0, bands: [Float] = []) {
        self.isEnabled = isEnabled
        self.preamp = Self.clamp(preamp)
        var values = bands.prefix(Self.frequencies.count).map(Self.clamp)
        values += [Float](repeating: 0, count: Self.frequencies.count - values.count)
        self.bands = values
    }

    private static func clamp(_ value: Float) -> Float {
        min(max(value.isFinite ? value : 0, range.lowerBound), range.upperBound)
    }

    /// Die Voreinstellung mit genau diesen Bändern, falls es eine gibt.
    public var preset: Preset? {
        Preset.all.first { preset in
            zip(preset.bands, bands).allSatisfy { abs($0 - $1) < 0.01 }
        }
    }

    public mutating func apply(_ preset: Preset) {
        bands = preset.bands
    }

    /// Überträgt die Einstellungen auf die Equalizer-Einheit der Engine.
    func apply(to unit: AVAudioUnitEQ) {
        unit.bypass = !isEnabled
        unit.globalGain = Self.clamp(preamp)
        for (index, band) in unit.bands.enumerated() where index < Self.frequencies.count {
            band.filterType = .parametric
            band.frequency = Self.frequencies[index]
            // Eine Oktave breit: Die Bänder liegen je eine Oktave auseinander.
            band.bandwidth = 1
            // Aus gespeicherten Einstellungen können weniger Bänder oder Werte außerhalb des Bereichs kommen:
            // Das Dekodieren läuft nicht durch `init`.
            band.gain = index < bands.count ? Self.clamp(bands[index]) : 0
            band.bypass = false
        }
    }

    public struct Preset: Sendable, Equatable, Identifiable {
        public var name: String
        public var bands: [Float]

        public var id: String { name }

        public static let flat = Preset(name: "Linear", bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

        /// Die Voreinstellungen von iTunes.
        public static let all: [Preset] = [
            Preset(name: "Akustik", bands: [5, 4.9, 3.95, 1.05, 2.15, 1.75, 3.5, 4.1, 3.55, 2.15]),
            Preset(name: "Bässe reduzieren", bands: [-5.5, -4.25, -3.5, -2.5, -1.25, 0, 0, 0, 0, 0]),
            Preset(name: "Bässe verstärken", bands: [5.5, 4.25, 3.5, 2.5, 1.25, 0, 0, 0, 0, 0]),
            Preset(name: "Dance", bands: [3.57, 6.55, 4.99, 0, 1.92, 3.65, 5.15, 4.54, 3.59, 0]),
            Preset(name: "Deep", bands: [4.95, 3.55, 1.75, 1, 2.85, 2.5, 1.45, -2.15, -3.55, -4.6]),
            Preset(name: "Electronic", bands: [4.25, 3.8, 1.2, 0, -2.15, 2.25, 0.85, 1.25, 3.95, 4.8]),
            Preset(name: "Gesang verstärken", bands: [-1.5, -3, -3, 1.5, 3.75, 3.75, 3, 1.5, 0, -1.5]),
            Preset(name: "Hip-Hop", bands: [5, 4.25, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3]),
            Preset(name: "Höhen reduzieren", bands: [0, 0, 0, 0, 0, -1.25, -2.5, -3.5, -4.25, -5.5]),
            Preset(name: "Höhen verstärken", bands: [0, 0, 0, 0, 0, 1.25, 2.5, 3.5, 4.25, 5.5]),
            Preset(name: "Jazz", bands: [4, 3, 1.5, 2.25, -1.5, -1.5, 0, 1.5, 3, 3.75]),
            Preset(name: "Klassik", bands: [4.75, 3.75, 3, 2.5, -1.5, -1.5, 0, 2.25, 3.25, 3.75]),
            Preset(name: "Klavier", bands: [3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5]),
            Preset(name: "Kleine Lautsprecher", bands: [5.5, 4.25, 3.5, 2.5, 1.25, 0, -1.25, -2.5, -3.5, -4.25]),
            Preset(name: "Latin", bands: [4.5, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 4.5]),
            flat,
            Preset(name: "Loudness", bands: [6, 4, 0, 0, -2, 0, -1, -5, 5, 1]),
            Preset(name: "Lounge", bands: [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1]),
            Preset(name: "Pop", bands: [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5]),
            Preset(name: "R&B", bands: [2.62, 6.92, 5.65, 1.33, -2.19, -1.5, 2.32, 2.65, 3, 3.75]),
            Preset(name: "Rock", bands: [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5]),
            Preset(name: "Sprache", bands: [-3.46, -0.47, 0, 0.69, 3.46, 4.61, 4.84, 4.28, 2.54, 0]),
        ]
    }
}

/// Verstärkung eines Titels aus seinen ReplayGain-Angaben.
public enum VolumeAdjustment {
    public enum Mode: String, Sendable, CaseIterable {
        case off
        /// Jeder Titel gleich laut.
        case track
        /// Jedes Album gleich laut; die Unterschiede zwischen den Titeln eines Albums bleiben.
        case album
    }

    /// Faktor, mit dem das Audio multipliziert wird (1 = unverändert).
    ///
    /// Fehlt die gewünschte Angabe, gilt die andere. Ist ein Spitzenpegel bekannt, wird nie so weit
    /// angehoben, dass der Titel übersteuert.
    public static func factor(
        mode: Mode, trackGain: Double?, albumGain: Double?, trackPeak: Double?, albumPeak: Double?
    ) -> Float {
        let choice: (gain: Double?, peak: Double?)
        switch mode {
        case .off: return 1
        case .track: choice = trackGain != nil ? (trackGain, trackPeak) : (albumGain, albumPeak)
        case .album: choice = albumGain != nil ? (albumGain, albumPeak) : (trackGain, trackPeak)
        }
        guard let gain = choice.gain, gain.isFinite else { return 1 }
        var factor = pow(10, min(max(gain, -24), 24) / 20)
        if let peak = choice.peak, peak.isFinite, peak > 0 {
            factor = min(factor, 1 / peak)
        }
        return Float(factor)
    }
}
