import AVFoundation
import Foundation
import Testing
@testable import AudioEngine

/// Was ein Mischpult von Anfang bis Ende geliefert hat.
struct Rendered: Sendable {
    var left: [Float] = []
    var right: [Float] = []
    /// Titelwechsel, mit der Stelle im gesamten Strom.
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

/// Wartet, bis das Deck seine Datei ganz dekodiert hat (die Testdateien sind kürzer als der Vorrat).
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

/// Holt alles ab, bis das Mischpult das Ende meldet. `onRound` läuft vor jeder Runde mit der Zahl der
/// bisher gelieferten Frames.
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

/// Der erste Kanal einer Testdatei, so wie der Decoder ihn liefert.
func reference(_ name: String) throws -> [Float] {
    let decoder = try AudioDecoder(
        source: FileByteSource(url: Fixture.url(name)), fileExtension: URL(filePath: name).pathExtension
    )
    return try decodeAll(decoder)
}

/// Größte Abweichung zweier Folgen, Stelle für Stelle.
func maxDifference(_ a: some Collection<Float>, _ b: some Collection<Float>) -> Float {
    zip(a, b).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

/// Größter Sprung zwischen zwei benachbarten Abtastwerten.
func maxStep(_ samples: ArraySlice<Float>) -> Float {
    zip(samples, samples.dropFirst()).reduce(0) { max($0, abs($1.0 - $1.1)) }
}

/// Die Testdateien `gap-a` und `gap-b` sind die beiden Hälften von `gap-full`: ein durchgehender Ton, der
/// stetig höher wird. Jede Lücke, jede Überlappung und jeder Knacks an der Nahtstelle fällt damit auf.
@Suite("Mischpult")
struct MixdownTests {
    private let half = 132_300

    @Test("Zwei Teile eines Albums schließen ohne Lücke aneinander an")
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
        // Verlustfrei und gleiche Abtastrate: Der Strom ist Wert für Wert die ungeteilte Aufnahme.
        #expect(result.left.count == whole.count)
        #expect(result.left == whole)
        #expect(result.marks == [
            Mixdown.Mark(frame: 0, token: 1, position: 0), Mixdown.Mark(frame: half, token: 2, position: 0),
        ])
        #expect(result.retired == [1, 2])
        #expect(result.failures.isEmpty)
        #expect(result.right != result.left)
    }

    @Test("Lückenlos auch, wenn das Ausgabegerät eine andere Abtastrate hat")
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
        // Die Umrechnung läuft über die Titelgrenze durch: kein Unterschied zur ungeteilten Aufnahme.
        let difference = maxDifference(joined.left, whole.left)
        print("MESSWERT lückenlos 48 kHz: Abweichung \(difference), Länge \(joined.left.count)")
        #expect(difference < 0.000_1)
        #expect(joined.marks.count == 2)
        #expect(abs((joined.marks.last?.frame ?? 0) - 144_000) <= 2)
        #expect(joined.marks.last?.token == 2)
    }

    @Test("MP3 und AAC: Die Teile sind genau so lang wie die Musik und schließen glatt an", arguments: ["mp3", "m4a"])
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
        // Die Füllstücke am Anfang und Ende der Dateien sind weg: keine Lücke, keine Überlappung.
        #expect(result.left.count == whole.count)
        #expect(result.marks.last == Mixdown.Mark(frame: half, token: 2, position: 0))
        let seam = (half - 2_000)..<(half + 2_000)
        let difference = maxDifference(result.left[seam], whole[seam])
        let step = maxStep(result.left[seam])
        print("MESSWERT lückenlos \(suffix): Abweichung an der Naht \(difference), größter Sprung \(step), sonst \(maxStep(result.left[20_000..<24_000]))")
        #expect(difference < 0.03)
        #expect(step < maxStep(whole[seam]) * 1.5)
    }

    @Test("Hat der nächste Titel ein anderes Format, folgt er trotzdem ohne Pause")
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
        print("MESSWERT anderes Format: Abweichung \(difference), Länge \(result.left.count)")
        #expect(difference < 0.01)
    }

    @Test("Überblenden: Der alte Titel blendet aus, während der neue einblendet")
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
        // Eine Sekunde Überlappung: Der Strom ist um genau diese Sekunde kürzer.
        #expect(result.left.count == 2 * half - fade)
        // Der neue Titel gilt ab dem Beginn der Blende.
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

    @Test("Überblenden rechnet auch bei anderer Abtastrate des Ausgabegeräts richtig")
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
        // Zwei verschiedene Töne mit gleicher Leistung: In der Mitte der Blende bleibt es gleich laut.
        let before = rms(result.left[40_000..<60_000])
        let middle = rms(result.left[110_000..<130_000])
        print("MESSWERT Überblenden 48 kHz: Pegel vorher \(before), in der Blende \(middle), Länge \(result.left.count)")
        #expect(abs(middle - before) < before * 0.15)
    }

    @Test("Ist ein Titel kürzer als die Blende, wird nichts abgeschnitten")
    func crossfadeWithShortTracks() async throws {
        // Der laufende Titel (3 s) ist kürzer als die Blende (5 s): Sie beginnt sofort und dauert 3 s.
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

        // Der neue Titel (2 s) endet, bevor der alte (noch 4 s) ausgeblendet ist: Der alte läuft zu Ende.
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
        // Am Schluss ist der alte Titel ausgeblendet: kein hörbarer Abriss.
        #expect(long.left.suffix(200).allSatisfy { abs($0) < 0.01 })
        #expect(rms(long.left[(5 * 44_100)..<(5 * 44_100 + 8_000)]) > 0.01)
    }

    @Test("Die Lautstärkeanpassung gilt je Titel")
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

    @Test("Der nächste Titel darf auch erst später angekündigt oder wieder zurückgenommen werden")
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

    @Test("Wartet auf langsames Laden, ohne etwas zu verlieren")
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

    @Test("Lässt sich der nächste Titel nicht lesen, spielt der laufende ungestört zu Ende")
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

    @Test("Beginnt mitten im Titel und nennt die Stelle")
    func startsAtPosition() async throws {
        let result = try await onThread {
            let a = try makeDeck("gap-full.flac", token: 1, at: 1.5)
            try waitDecoded(a)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: a)
            let first = try renderAll(mixdown)
            // Spulen: zurück auf eine frühere Stelle.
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

@Suite("Lautstärkeanpassung und Equalizer")
struct GainAndEqualizerTests {
    @Test("ReplayGain: Titel- oder Albumwert, ersatzweise der andere")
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

    @Test("ReplayGain hebt nie so weit an, dass es übersteuert")
    func replayGainClipping() {
        let boosted = VolumeAdjustment.factor(mode: .track, trackGain: 6.0206, albumGain: nil, trackPeak: 0.8, albumPeak: nil)
        #expect(abs(boosted - 1.25) < 0.000_1)
        let free = VolumeAdjustment.factor(mode: .track, trackGain: 6.0206, albumGain: nil, trackPeak: nil, albumPeak: nil)
        #expect(abs(free - 2) < 0.000_1)
        // Absenken bleibt, auch wenn der Spitzenpegel mehr erlaubte.
        let lowered = VolumeAdjustment.factor(mode: .track, trackGain: -6.0206, albumGain: nil, trackPeak: 0.5, albumPeak: nil)
        #expect(abs(lowered - 0.5) < 0.000_1)
        // Unsinnige Werte bleiben im Rahmen.
        #expect(VolumeAdjustment.factor(mode: .track, trackGain: 90, albumGain: nil, trackPeak: nil, albumPeak: nil) < 16)
    }

    @Test("Equalizer: zehn Bänder, Werte im Regelbereich, Voreinstellungen")
    func equalizerSettings() throws {
        #expect(Equalizer.frequencies.count == 10)
        let odd = Equalizer(isEnabled: true, preamp: 40, bands: [3, -30, .nan])
        #expect(odd.preamp == 12)
        #expect(odd.bands == [3, -12, 0, 0, 0, 0, 0, 0, 0, 0])

        var equalizer = Equalizer()
        #expect(equalizer.isEnabled == false)
        #expect(equalizer.preset == .flat)
        let rock = try #require(Equalizer.Preset.all.first { $0.name == "Rock" })
        equalizer.apply(rock)
        #expect(equalizer.preset == rock)
        equalizer.bands[4] += 1
        #expect(equalizer.preset == nil)

        #expect(Equalizer.Preset.all.count == 22)
        #expect(Set(Equalizer.Preset.all.map(\.name)).count == 22)
        for preset in Equalizer.Preset.all {
            #expect(preset.bands.count == 10)
            #expect(preset.bands.allSatisfy { Equalizer.range.contains($0) })
        }
        let decoded = try JSONDecoder().decode(Equalizer.self, from: JSONEncoder().encode(equalizer))
        #expect(decoded == equalizer)
    }

    @Test("Equalizer verändert den Klang nur, wenn er eingeschaltet ist")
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
