@preconcurrency import AVFoundation
import Foundation

/// Equalizer settings: ten bands and a preamp, as in iTunes.
public struct Equalizer: Sendable, Equatable, Codable {
    /// Center frequencies of the bands in hertz.
    public static let frequencies: [Float] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    /// Adjustment range per band and for the preamp in decibels.
    public static let range: ClosedRange<Float> = -12...12

    public var isEnabled: Bool
    /// Preamp gain in decibels.
    public var preamp: Float
    /// Boost per band in decibels, in the order of `frequencies`.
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

    // MARK: - Coding

    // The stored format holds only these three values; the preset is derived from the bands, so neither
    // its identifier nor its (localized) name is ever written. Keep it that way.
    private enum CodingKeys: String, CodingKey {
        case isEnabled, preamp, bands
    }

    /// Reads settings saved by any earlier version. Missing values fall back to the defaults, and the
    /// values go through `init` so they end up in range with exactly ten bands.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            preamp: try container.decodeIfPresent(Float.self, forKey: .preamp) ?? 0,
            bands: try container.decodeIfPresent([Float].self, forKey: .bands) ?? []
        )
    }

    // MARK: - Presets

    /// The preset with exactly these bands, if there is one.
    public var preset: Preset? {
        Preset.all.first { preset in
            zip(preset.bands, bands).allSatisfy { abs($0 - $1) < 0.01 }
        }
    }

    public mutating func apply(_ preset: Preset) {
        bands = preset.bands
    }

    /// Transfers the settings to the engine's equalizer unit.
    func apply(to unit: AVAudioUnitEQ) {
        unit.bypass = !isEnabled
        unit.globalGain = Self.clamp(preamp)
        for (index, band) in unit.bands.enumerated() where index < Self.frequencies.count {
            band.filterType = .parametric
            band.frequency = Self.frequencies[index]
            // One octave wide: the bands are one octave apart.
            band.bandwidth = 1
            // `bands` is public and may have been set to fewer values or values out of range.
            band.gain = index < bands.count ? Self.clamp(bands[index]) : 0
            band.bypass = false
        }
    }

    public struct Preset: Sendable, Equatable, Identifiable {
        /// Stable identifier such as `"rock"`. Not localized and never shown; use it to store or tag a preset.
        public let id: String
        public var bands: [Float]

        /// The name shown to people, in the current language.
        public var name: String { Self.displayName(for: id) }

        public static let flat = Preset(id: "flat", bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

        /// The iTunes presets, sorted by their name in the current language.
        public static let all: [Preset] = [
            Preset(id: "acoustic", bands: [5, 4.9, 3.95, 1.05, 2.15, 1.75, 3.5, 4.1, 3.55, 2.15]),
            Preset(id: "bassBooster", bands: [5.5, 4.25, 3.5, 2.5, 1.25, 0, 0, 0, 0, 0]),
            Preset(id: "bassReducer", bands: [-5.5, -4.25, -3.5, -2.5, -1.25, 0, 0, 0, 0, 0]),
            Preset(id: "classical", bands: [4.75, 3.75, 3, 2.5, -1.5, -1.5, 0, 2.25, 3.25, 3.75]),
            Preset(id: "dance", bands: [3.57, 6.55, 4.99, 0, 1.92, 3.65, 5.15, 4.54, 3.59, 0]),
            Preset(id: "deep", bands: [4.95, 3.55, 1.75, 1, 2.85, 2.5, 1.45, -2.15, -3.55, -4.6]),
            Preset(id: "electronic", bands: [4.25, 3.8, 1.2, 0, -2.15, 2.25, 0.85, 1.25, 3.95, 4.8]),
            flat,
            Preset(id: "hipHop", bands: [5, 4.25, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3]),
            Preset(id: "jazz", bands: [4, 3, 1.5, 2.25, -1.5, -1.5, 0, 1.5, 3, 3.75]),
            Preset(id: "latin", bands: [4.5, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 4.5]),
            Preset(id: "loudness", bands: [6, 4, 0, 0, -2, 0, -1, -5, 5, 1]),
            Preset(id: "lounge", bands: [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1]),
            Preset(id: "piano", bands: [3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5]),
            Preset(id: "pop", bands: [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5]),
            Preset(id: "rnb", bands: [2.62, 6.92, 5.65, 1.33, -2.19, -1.5, 2.32, 2.65, 3, 3.75]),
            Preset(id: "rock", bands: [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5]),
            Preset(id: "smallSpeakers", bands: [5.5, 4.25, 3.5, 2.5, 1.25, 0, -1.25, -2.5, -3.5, -4.25]),
            Preset(id: "spokenWord", bands: [-3.46, -0.47, 0, 0.69, 3.46, 4.61, 4.84, 4.28, 2.54, 0]),
            Preset(id: "trebleBooster", bands: [0, 0, 0, 0, 0, 1.25, 2.5, 3.5, 4.25, 5.5]),
            Preset(id: "trebleReducer", bands: [0, 0, 0, 0, 0, -1.25, -2.5, -3.5, -4.25, -5.5]),
            Preset(id: "vocalBooster", bands: [-1.5, -3, -3, 1.5, 3.75, 3.75, 3, 1.5, 0, -1.5]),
        ].sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        private static func displayName(for id: String) -> String {
            switch id {
            case "acoustic": String(localized: "Acoustic", bundle: .module)
            case "bassBooster": String(localized: "Bass Booster", bundle: .module)
            case "bassReducer": String(localized: "Bass Reducer", bundle: .module)
            case "classical": String(localized: "Classical", bundle: .module)
            case "dance": String(localized: "Dance", bundle: .module)
            case "deep": String(localized: "Deep", bundle: .module)
            case "electronic": String(localized: "Electronic", bundle: .module)
            case "flat": String(localized: "Flat", bundle: .module)
            case "hipHop": String(localized: "Hip-Hop", bundle: .module)
            case "jazz": String(localized: "Jazz", bundle: .module)
            case "latin": String(localized: "Latin", bundle: .module)
            case "loudness": String(localized: "Loudness", bundle: .module)
            case "lounge": String(localized: "Lounge", bundle: .module)
            case "piano": String(localized: "Piano", bundle: .module)
            case "pop": String(localized: "Pop", bundle: .module)
            case "rnb": String(localized: "R&B", bundle: .module)
            case "rock": String(localized: "Rock", bundle: .module)
            case "smallSpeakers": String(localized: "Small Speakers", bundle: .module)
            case "spokenWord": String(localized: "Spoken Word", bundle: .module)
            case "trebleBooster": String(localized: "Treble Booster", bundle: .module)
            case "trebleReducer": String(localized: "Treble Reducer", bundle: .module)
            case "vocalBooster": String(localized: "Vocal Booster", bundle: .module)
            default: id
            }
        }
    }
}

/// Gain for a song from its ReplayGain values.
public enum VolumeAdjustment {
    public enum Mode: String, Sendable, CaseIterable {
        case off
        /// Every song equally loud.
        case track
        /// Every album equally loud; the differences between the songs of an album remain.
        case album
    }

    /// Factor the audio is multiplied by (1 = unchanged).
    ///
    /// If the requested value is missing, the other one is used. If a peak level is known, the song is
    /// never boosted so far that it clips.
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
