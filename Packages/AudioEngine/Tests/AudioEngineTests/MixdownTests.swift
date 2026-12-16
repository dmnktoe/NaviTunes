import AVFoundation
import Foundation
import Testing
@testable import AudioEngine

/// What a mixer delivered from start to end.
struct Rendered: Sendable {
    var left: [Float] = []
    var right: [Float] = []
    /// Song changes, with their position in the whole stream.
    var marks: [Mixdown.Mark] = []
    var failures: [Int] = []
    var retired: [Int] = []
    var starvedRounds = 0
    var didEnd = false
}

enum MixdownTestError: Error { case timeout }

func streamFormat(_ rate: Double) -> AVAudioFormat {
    AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
}

func makeDeck(_ name: String, token: Int, gain: Float = 1, at position: TimeInterval = 0) throws -> Deck {
    let deck = Deck(
        token: token, source: try FileByteSource(url: Fixture.url(name)),
        fileExtension: URL(filePath: name).pathExtension, gain: gain, startPosition: position, wake: {}
    )
    deck.start()
    return deck
}

/// Waits until the deck has decoded its whole file (the test files are shorter than the buffer).
func waitDecoded(_ decks: Deck...) throws {
    let deadline = Date().addingTimeInterval(10)
    for deck in decks {
        while true {
            let status = deck.status()
            if status.reachedEnd || status.failure != nil { break }
            if Date() > deadline { throw MixdownTestError.timeout }
            Thread.sleep(forTimeInterval: 0.002)
        }
    }
}

/// Picks up everything until the mixer reports the end. `onRound` runs before every round with the number
/// of frames delivered so far.
func renderAll(
    _ mixdown: Mixdown, frames: Int = 4_096, timeout: TimeInterval = 15, onRound: (Int) -> Void = { _ in }
) throws -> Rendered {
    var result = Rendered()
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        onRound(result.left.count)
        let output = mixdown.render(frames: frames)
        for mark in output.marks {
            result.marks.append(Mixdown.Mark(frame: result.left.count + mark.frame, token: mark.token, position: mark.position))
        }
        result.failures += output.failures.map(\.token)
        result.retired += output.retired
        if let buffer = output.buffer, let data = buffer.floatChannelData {
            let count = Int(buffer.frameLength)
            result.left.append(contentsOf: UnsafeBufferPointer(start: data[0], count: count))
            result.right.append(contentsOf: UnsafeBufferPointer(start: data[1], count: count))
        }
        switch output.state {
        case .ended:
            result.didEnd = true
            return result
        case .starved:
            result.starvedRounds += 1
            if Date() > deadline { throw MixdownTestError.timeout }
            Thread.sleep(forTimeInterval: 0.002)
        case .more:
            break
        }
    }
}

/// The first channel of a test file, as the decoder delivers it.
func reference(_ name: String) throws -> [Float] {
    let decoder = try AudioDecoder(
        source: FileByteSource(url: Fixture.url(name)), fileExtension: URL(filePath: name).pathExtension
    )
    return try decodeAll(decoder)
}

/// Largest difference between two sequences, position by position.
func maxDifference(_ a: some Collection<Float>, _ b: some Collection<Float>) -> Float {
    zip(a, b).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

/// Largest step between two adjacent samples.
func maxStep(_ samples: ArraySlice<Float>) -> Float {
    zip(samples, samples.dropFirst()).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

/// The test files `gap-a` and `gap-b` are the two halves of `gap-full`: a continuous tone that rises steadily.
/// Any gap, any overlap and any click at the seam stands out with it.
@Suite("Mixer")
struct MixdownTests {
    private let half = 132_300

    @Test("Two parts of an album join without a gap")
    func gaplessJoin() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            return try renderAll(mixdown)
        }
        let whole = try reference("gap-full.flac")
        // Lossless and the same sample rate: the stream is the undivided recording, value for value.
        #expect(result.left.count == whole.count)
        #expect(result.left == whole)
        #expect(result.marks == [
            Mixdown.Mark(frame: 0, token: 1, position: 0), Mixdown.Mark(frame: half, token: 2, position: 0),
        ])
        #expect(result.retired == [1, 2])
        #expect(result.failures.isEmpty)
        #expect(result.right != result.left)
    }

    @Test("Gapless also when the output device has a different sample rate")
    func gaplessJoinResampled() async throws {
        let (joined, whole) = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            let full = try makeDeck("gap-full.flac", token: 3)
            try waitDecoded(a, b, full)
            let mixdown = Mixdown(format: streamFormat(48_000))
            mixdown.reset(main: a, next: (b, .gapless))
            let joined = try renderAll(mixdown)
            mixdown.reset(main: full)
            return (joined, try renderAll(mixdown))
        }
        #expect(abs(joined.left.count - 288_000) <= 64)
        #expect(joined.left.count == whole.left.count)
        // The conversion runs across the song boundary: no difference from the undivided recording.
        let difference = maxDifference(joined.left, whole.left)
        print("MEASURED gapless 48 kHz: difference \(difference), length \(joined.left.count)")
        #expect(difference < 0.000_1)
        #expect(joined.marks.count == 2)
        #expect(abs((joined.marks.last?.frame ?? 0) - 144_000) <= 2)
        #expect(joined.marks.last?.token == 2)
    }

    @Test("MP3 and AAC: the parts are exactly as long as the music and join smoothly", arguments: ["mp3", "m4a"])
    func gaplessLossy(suffix: String) async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.\(suffix)", token: 1)
            let b = try makeDeck("gap-b.\(suffix)", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            return try renderAll(mixdown)
        }
        let whole = try reference("gap-full.flac")
        // The padding at the start and end of the files is gone: no gap, no overlap.
        #expect(result.left.count == whole.count)
        #expect(result.marks.last == Mixdown.Mark(frame: half, token: 2, position: 0))
        let seam = (half - 2_000)..<(half + 2_000)
        let difference = maxDifference(result.left[seam], whole[seam])
        let step = maxStep(result.left[seam])
        print("MEASURED gapless \(suffix): difference at the seam \(difference), largest step \(step), elsewhere \(maxStep(result.left[20_000..<24_000]))")
        #expect(difference < 0.03)
        #expect(step < maxStep(whole[seam]) * 1.5)
    }

    @Test("If the next song has a different format, it still follows without a pause")
    func joinAcrossFormats() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b-48k.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            return try renderAll(mixdown)
        }
        let whole = try reference("gap-full.flac")
        #expect(abs(result.left.count - whole.count) <= 64)
        #expect(Array(result.left[..<half]) == Array(whole[..<half]))
        #expect(result.marks.last == Mixdown.Mark(frame: half, token: 2, position: 0))
        let body = (half + 4_000)..<(half + 100_000)
        let difference = maxDifference(result.left[body], whole[body])
        print("MEASURED different format: difference \(difference), length \(result.left.count)")
        #expect(difference < 0.01)
    }

    @Test("Crossfade: the old song fades out while the new one fades in")
    func crossfade() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .crossfade(1)))
            return try renderAll(mixdown)
        }
        let first = try reference("gap-a.flac")
        let second = try reference("gap-b.flac")
        let fade = 44_100
        let start = half - fade
        // One second of overlap: the stream is shorter by exactly this second.
        #expect(result.left.count == 2 * half - fade)
        // The new song counts from the start of the fade.
        #expect(result.marks == [
            Mixdown.Mark(frame: 0, token: 1, position: 0), Mixdown.Mark(frame: start, token: 2, position: 0),
        ])
        #expect(Array(result.left[..<start]) == Array(first[..<start]))
        var worst: Float = 0
        for index in 0..<fade {
            let progress = Double(index) / Double(fade)
            let expected = first[start + index] * Float(cos(progress * .pi / 2)) + second[index] * Float(sin(progress * .pi / 2))
            worst = max(worst, abs(result.left[start + index] - expected))
        }
        #expect(worst < 0.000_01)
        #expect(Array(result.left[half...]) == Array(second[fade...]))
        #expect(Set(result.retired) == [1, 2])
    }

    @Test("Crossfade also computes correctly with a different output sample rate")
    func crossfadeResampled() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(48_000))
            mixdown.reset(main: a, next: (b, .crossfade(1)))
            return try renderAll(mixdown)
        }
        #expect(abs(result.left.count - (288_000 - 48_000)) <= 128)
        #expect(abs((result.marks.last?.frame ?? 0) - 96_000) <= 64)
        // Two different tones with equal power: in the middle of the fade the loudness stays the same.
        let before = rms(result.left[40_000..<60_000])
        let middle = rms(result.left[110_000..<130_000])
        print("MEASURED crossfade 48 kHz: level before \(before), during the fade \(middle), length \(result.left.count)")
        #expect(abs(middle - before) < before * 0.15)
    }

    @Test("If a song is shorter than the fade, nothing is cut off")
    func crossfadeWithShortTracks() async throws {
        // The current song (3 s) is shorter than the fade (5 s): it begins at once and lasts 3 s.
        let short = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .crossfade(5)))
            return try renderAll(mixdown)
        }
        #expect(short.left.count == half)
        #expect(short.marks.map(\.token) == [1, 2])
        #expect(short.marks.last?.frame == 0)
        #expect(abs(short.left[half - 1]) <= 0.26)

        // The new song (2 s) ends before the old one (4 s left) has faded out: the old one plays to the end.
        let long = try await onThread {
            let a = try makeDeck("gap-full.flac", token: 1)
            let b = try makeDeck("tone.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .crossfade(4)))
            return try renderAll(mixdown)
        }
        #expect(long.left.count == 2 * half)
        #expect(long.marks.last == Mixdown.Mark(frame: 2 * 44_100, token: 2, position: 0))
        #expect(long.didEnd)
        // At the end the old song has faded out: no audible cut.
        #expect(long.left.suffix(200).allSatisfy { abs($0) < 0.01 })
        #expect(rms(long.left[(5 * 44_100)..<(5 * 44_100 + 8_000)]) > 0.01)
    }

    @Test("Sound Check applies per song")
    func gainPerDeck() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1, gain: 0.5)
            let b = try makeDeck("gap-b.flac", token: 2, gain: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            return try renderAll(mixdown)
        }
        let whole = try reference("gap-full.flac")
        #expect(maxDifference(result.left[..<half], whole[..<half].map { $0 * 0.5 }) < 0.000_001)
        #expect(maxDifference(result.left[half...], whole[half...].map { $0 * 2 }) < 0.000_001)
    }

    @Test("The next song may also be announced later or withdrawn again")
    func nextSetLater() async throws {
        let (late, withdrawn) = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let b = try makeDeck("gap-b.flac", token: 2)
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a)
            let late = try renderAll(mixdown) { frames in
                if frames > 60_000, frames < 70_000 { mixdown.setNext((b, .gapless)) }
            }

            let c = try makeDeck("gap-a.flac", token: 3)
            let d = try makeDeck("gap-b.flac", token: 4)
            try waitDecoded(c, d)
            mixdown.reset(main: c, next: (d, .gapless))
            let withdrawn = try renderAll(mixdown) { frames in
                if frames > 60_000 { mixdown.setNext(nil) }
            }
            return (late, withdrawn)
        }
        #expect(late.left == (try reference("gap-full.flac")))
        #expect(withdrawn.left == (try reference("gap-a.flac")))
        #expect(withdrawn.marks.map(\.token) == [3])
    }

    @Test("Waits for slow loading without losing anything")
    func starvation() async throws {
        let result = try await onThread {
            let data = try Fixture.data("gap-a.flac")
            let source = TrickleSource(data: data, initiallyAvailable: 20_000)
            let a = Deck(token: 1, source: source, fileExtension: "flac", wake: {})
            a.start()
            let b = try makeDeck("gap-b.flac", token: 2)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            source.deliverGradually(chunk: 8_000, every: 0.01)
            return try renderAll(mixdown)
        }
        #expect(result.starvedRounds > 0)
        #expect(result.left == (try reference("gap-full.flac")))
    }

    @Test("If the next song can't be read, the current one plays to the end undisturbed")
    func brokenNext() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-a.flac", token: 1)
            let source = TrickleSource(data: Data(repeating: 7, count: 50_000), initiallyAvailable: 50_000)
            let b = Deck(token: 2, source: source, fileExtension: "flac", wake: {})
            b.start()
            try waitDecoded(a, b)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a, next: (b, .gapless))
            return try renderAll(mixdown)
        }
        #expect(result.failures == [2])
        #expect(result.left == (try reference("gap-a.flac")))
        #expect(result.didEnd)
    }

    @Test("Starts in the middle of a song and reports the position")
    func startsAtPosition() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-full.flac", token: 1, at: 1.5)
            try waitDecoded(a)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a)
            let first = try renderAll(mixdown)
            // Seeking: back to an earlier position.
            a.seek(to: 4)
            mixdown.reset(main: a)
            let second = try renderAll(mixdown)
            return (first, second)
        }
        let whole = try reference("gap-full.flac")
        #expect(result.0.marks == [Mixdown.Mark(frame: 0, token: 1, position: 1.5)])
        #expect(result.0.left == Array(whole[66_150...]))
        #expect(result.1.marks == [Mixdown.Mark(frame: 0, token: 1, position: 4)])
        #expect(result.1.left == Array(whole[176_400...]))
    }
}

@Suite("Sound Check and equalizer")
struct GainAndEqualizerTests {
    @Test("ReplayGain: track or album value, falling back to the other")
    func replayGainChoice() {
        func factor(_ mode: VolumeAdjustment.Mode, track: Double?, album: Double?, trackPeak: Double? = nil, albumPeak: Double? = nil) -> Float {
            VolumeAdjustment.factor(mode: mode, trackGain: track, albumGain: album, trackPeak: trackPeak, albumPeak: albumPeak)
        }
        #expect(factor(.off, track: -6, album: -3) == 1)
        #expect(abs(factor(.track, track: -6.0206, album: -3) - 0.5) < 0.000_1)
        #expect(abs(factor(.album, track: -6, album: -12.0412) - 0.25) < 0.000_1)
        #expect(abs(factor(.album, track: -6.0206, album: nil) - 0.5) < 0.000_1)
        #expect(abs(factor(.track, track: nil, album: -6.0206) - 0.5) < 0.000_1)
        #expect(factor(.track, track: nil, album: nil) == 1)
        #expect(factor(.track, track: .nan, album: nil) == 1)
    }

    @Test("ReplayGain never boosts so far that it clips")
    func replayGainClipping() {
        let boosted = VolumeAdjustment.factor(mode: .track, trackGain: 6.0206, albumGain: nil, trackPeak: 0.8, albumPeak: nil)
        #expect(abs(boosted - 1.25) < 0.000_1)
        let free = VolumeAdjustment.factor(mode: .track, trackGain: 6.0206, albumGain: nil, trackPeak: nil, albumPeak: nil)
        #expect(abs(free - 2) < 0.000_1)
        // Lowering stays, even if the peak level would allow more.
        let lowered = VolumeAdjustment.factor(mode: .track, trackGain: -6.0206, albumGain: nil, trackPeak: 0.5, albumPeak: nil)
        #expect(abs(lowered - 0.5) < 0.000_1)
        // Nonsensical values stay within bounds.
        #expect(VolumeAdjustment.factor(mode: .track, trackGain: 90, albumGain: nil, trackPeak: nil, albumPeak: nil) < 16)
    }

    @Test("Equalizer: ten bands, values in range, presets")
    func equalizerSettings() throws {
        #expect(Equalizer.frequencies.count == 10)
        let odd = Equalizer(isEnabled: true, preamp: 40, bands: [3, -30, .nan])
        #expect(odd.preamp == 12)
        #expect(odd.bands == [3, -12, 0, 0, 0, 0, 0, 0, 0, 0])

        var equalizer = Equalizer()
        #expect(equalizer.isEnabled == false)
        #expect(equalizer.preset == .flat)
        let rock = try #require(Equalizer.Preset.all.first { $0.id == "rock" })
        equalizer.apply(rock)
        #expect(equalizer.preset == rock)
        equalizer.bands[4] += 1
        #expect(equalizer.preset == nil)

        #expect(Equalizer.Preset.all.count == 22)
        #expect(Set(Equalizer.Preset.all.map(\.id)).count == 22)
        #expect(Set(Equalizer.Preset.all.map(\.name)).count == 22)
        for preset in Equalizer.Preset.all {
            #expect(preset.bands.count == 10)
            #expect(preset.bands.allSatisfy { Equalizer.range.contains($0) })
        }
        let decoded = try JSONDecoder().decode(Equalizer.self, from: JSONEncoder().encode(equalizer))
        #expect(decoded == equalizer)
    }

    @Test("Equalizer: presets have stable identifiers and English names")
    func equalizerPresetNames() throws {
        // The identifiers are what the app may store or tag; they must never change.
        #expect(Set(Equalizer.Preset.all.map(\.id)) == [
            "acoustic", "bassBooster", "bassReducer", "classical", "dance", "deep", "electronic", "flat", "hipHop",
            "jazz", "latin", "loudness", "lounge", "piano", "pop", "rnb", "rock", "smallSpeakers", "spokenWord",
            "trebleBooster", "trebleReducer", "vocalBooster",
        ])
        #expect(Equalizer.Preset.flat.name == "Flat")
        let rock = try #require(Equalizer.Preset.all.first { $0.id == "rock" })
        #expect(rock.name == "Rock")
        let names = Equalizer.Preset.all.map(\.name)
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    @Test("Equalizer: settings saved by earlier versions still load")
    func equalizerLegacyDecoding() throws {
        // Exactly what the previous version wrote to `UserDefaults`: no preset name, the preset follows from the bands.
        let saved = #"{"isEnabled":true,"preamp":-2.5,"bands":[5,4,3,1.5,-0.5,-1,0.5,2.5,3.5,4.5]}"#
        let equalizer = try JSONDecoder().decode(Equalizer.self, from: Data(saved.utf8))
        #expect(equalizer.isEnabled)
        #expect(equalizer.preamp == -2.5)
        #expect(equalizer.preset?.id == "rock")

        // Out-of-range or incomplete values are brought into range, missing ones fall back to the defaults.
        let odd = #"{"isEnabled":false,"preamp":30,"bands":[-20,3]}"#
        let repaired = try JSONDecoder().decode(Equalizer.self, from: Data(odd.utf8))
        #expect(repaired == Equalizer(isEnabled: false, preamp: 12, bands: [-12, 3]))
        #expect(repaired.bands.count == 10)
        #expect(try JSONDecoder().decode(Equalizer.self, from: Data("{}".utf8)) == Equalizer())
    }

    @Test("Equalizer: the stored format stays the same")
    func equalizerStoredFormat() throws {
        var equalizer = Equalizer(isEnabled: true, preamp: 1)
        equalizer.apply(.flat)
        let data = try JSONEncoder().encode(equalizer)
        let keys = (try JSONSerialization.jsonObject(with: data) as? [String: Any]).map { Set($0.keys) }
        #expect(keys == Set(["isEnabled", "preamp", "bands"]))
    }

    @Test("The equalizer changes the sound only when it is on")
    func equalizerUnit() {
        let unit = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
        var equalizer = Equalizer(isEnabled: true, preamp: -3, bands: [6, 0, 0, 0, 0, 0, 0, 0, 0, -6])
        equalizer.apply(to: unit)
        #expect(unit.bypass == false)
        #expect(unit.globalGain == -3)
        #expect(unit.bands.map(\.frequency) == Equalizer.frequencies)
        #expect(unit.bands.first?.gain == 6)
        #expect(unit.bands.last?.gain == -6)
        #expect(unit.bands.allSatisfy { $0.filterType == .parametric && !$0.bypass })
        equalizer.isEnabled = false
        equalizer.apply(to: unit)
        #expect(unit.bypass)
    }
}
