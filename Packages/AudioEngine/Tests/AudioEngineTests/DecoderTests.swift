import AVFoundation
import Foundation
import Testing
@testable import AudioEngine

@Suite("Decoder")
struct DecoderTests {
    /// Die Testtöne: 2 Sekunden Sinus mit 440 Hz und halber Aussteuerung bei 44,1 kHz.
    static let tones: [(file: String, channels: UInt32, exact: Bool)] = [
        ("tone.flac", 2, true),
        ("tone.wav", 1, true),
        ("tone.mp3", 2, false),
        ("tone.m4a", 2, false),
        ("tone-faststart.m4a", 2, false),
    ]

    @Test("Liest alle unterstützten Formate vollständig", arguments: tones.map(\.file))
    func decodes(file: String) throws {
        let tone = Self.tones.first { $0.file == file }!
        let source = try FileByteSource(url: Fixture.url(file))
        let decoder = try AudioDecoder(source: source, fileExtension: URL(filePath: file).pathExtension)
        #expect(decoder.format.sampleRate == 44_100)
        #expect(decoder.format.channelCount == tone.channels)

        let samples = try decodeAll(decoder)
        if tone.exact {
            #expect(samples.count == 88_200)
        } else {
            // Verlustbehaftete Formate hängen Füllung an; mehr als ein paar hundertstel Sekunden sind es nicht.
            #expect(abs(samples.count - 88_200) < 3_000)
        }
        // Sinus mit Spitze 0,5 (ffmpeg erzeugt ihn mit 1/8 Aussteuerung, „volume=0.5“ halbiert).
        let level = rms(samples.dropFirst(4_410).dropLast(4_410))
        #expect(level > 0.02 && level < 0.4)
    }

    @Test("Spulen landet bildgenau", arguments: ["tone.flac", "tone.wav", "tone.mp3", "tone.m4a"])
    func seeks(file: String) throws {
        let ext = URL(filePath: file).pathExtension
        let whole = try decodeAll(AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext))

        let decoder = try AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext)
        try decoder.seek(toFrame: 44_100)
        let tail = try decodeAll(decoder)
        #expect(tail.count == whole.count - 44_100)
        // Dieselben Abtastwerte wie beim Durchlesen (verlustbehaftete Decoder schwingen kurz ein).
        let reference = whole[(44_100 + 4_096)..<(44_100 + 8_192)]
        let got = tail[4_096..<8_192]
        let difference = zip(reference, got).map { abs($0 - $1) }.max() ?? 1
        #expect(difference < 0.01)

        // Zurück an den Anfang geht ebenfalls.
        try decoder.seek(toFrame: 0)
        #expect(try decodeAll(decoder).count == whole.count)
    }

    @Test("Unbekanntes wird abgelehnt statt falsch gespielt")
    func rejectsUnsupported() throws {
        #expect(!AudioFormats.isPlayable(fileExtension: "xyz"))
        #expect(!AudioFormats.isPlayable(fileExtension: ""))
        #expect(AudioFormats.isPlayable(fileExtension: "FLAC"))
        #expect(AudioFormats.isPlayable(fileExtension: "mp3"))

        let noise = Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ 7) })
        #expect(throws: AudioDecoderError.self) {
            _ = try AudioDecoder(source: TrickleSource(data: noise, initiallyAvailable: noise.count), fileExtension: "xyz")
        }
        // Auch mit falscher Endung: Der Inhalt entscheidet.
        #expect(throws: AudioDecoderError.self) {
            _ = try AudioDecoder(source: TrickleSource(data: noise, initiallyAvailable: noise.count), fileExtension: "flac")
        }
    }

    /// FLAC, WAV und M4A mit Inhaltsverzeichnis am Anfang brauchen nur den Dateianfang.
    @Test("Spielt los, bevor die Datei vollständig geladen ist", arguments: ["long.flac", "long-faststart.m4a", "tone.wav"])
    func startsBeforeDownloadCompletes(file: String) async throws {
        let data = try Fixture.data(file)
        let ext = URL(filePath: file).pathExtension
        // Nur das erste Viertel ist da.
        let source = TrickleSource(data: data, initiallyAvailable: data.count / 4)
        // Sicherheitsnetz: Will der Decoder doch mehr, hängt der Test nicht, sondern schlägt unten fehl.
        let rescue = Task {
            try await Task.sleep(for: .seconds(2))
            source.deliverAll()
        }
        let first = try await onThread {
            let decoder = try AudioDecoder(source: source, fileExtension: ext)
            return try decoder.read(frames: 4_096)?.frameLength ?? 0
        }
        rescue.cancel()
        #expect(first == 4_096)
        #expect(source.highestRequestedByte <= Int64(data.count / 4), "liest bis Byte \(source.highestRequestedByte) von \(data.count)")
    }

    /// MP3, Ogg und M4A mit Inhaltsverzeichnis am Ende sehen beim Öffnen ans Dateiende. Dafür holt
    /// `ProgressiveDownload` das Ende vorab; hier genügt, dass Anfang und Ende zusammen reichen.
    @Test("Braucht bei manchen Formaten zusätzlich nur das Dateiende", arguments: ["long.mp3", "long-plain.mp3", "long.m4a", "long-alac.m4a"])
    func startsWithHeadAndTail(file: String) async throws {
        try #require(AudioFormats.isPlayable(fileExtension: URL(filePath: file).pathExtension))
        let data = try Fixture.data(file)
        let ext = URL(filePath: file).pathExtension
        // Die Hälfte statt eines Viertels, weil der Decoder in Blöcken von 64 KB liest und die Testdatei klein ist.
        let head = data.count / 2
        let source = TrickleSource(data: data, initiallyAvailable: head, tailAvailable: 24_000)
        let rescue = Task {
            try await Task.sleep(for: .seconds(2))
            source.deliverAll()
        }
        let first = try await onThread {
            let decoder = try AudioDecoder(source: source, fileExtension: ext)
            return try decoder.read(frames: 4_096)?.frameLength ?? 0
        }
        rescue.cancel()
        #expect(first == 4_096)
        #expect(source.availableBytes == head, "kam nicht ohne den Rest der Datei aus")
    }

    /// Opus liest macOS inzwischen selbst. Beim Öffnen geht es allerdings die ganze Datei durch;
    /// gespielt wird also erst, wenn sie vollständig geladen ist.
    @Test("Opus spielt direkt, wo macOS es kann")
    func opus() throws {
        print("Abspielbare Endungen laut macOS: \(AudioFormats.playableExtensions.sorted().joined(separator: " "))")
        try #require(AudioFormats.isPlayable(fileExtension: "opus"))
        let decoder = try AudioDecoder(source: FileByteSource(url: Fixture.url("long.opus")), fileExtension: "opus")
        #expect(decoder.format.sampleRate == 48_000)
        let samples = try decodeAll(decoder)
        #expect(abs(samples.count - 960_000) < 3_000)
        // ffmpegs Sinus hat ein Achtel Vollausschlag, hier noch halbiert: Effektivwert 0,044.
        #expect(abs(rms(samples) - 0.044) < 0.005)
    }

    @Test("Liefert bei tröpfelnden Daten dasselbe wie aus der fertigen Datei", arguments: ["tone.flac", "tone.mp3", "tone.m4a"])
    func progressiveMatchesFile(file: String) async throws {
        let data = try Fixture.data(file)
        let ext = URL(filePath: file).pathExtension
        let expected = try decodeAll(AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext))

        let source = TrickleSource(data: data, initiallyAvailable: 1_000)
        source.deliverGradually(chunk: 4_000, every: 0.002)
        let got = try await onThread {
            try decodeAll(AudioDecoder(source: source, fileExtension: ext))
        }
        #expect(got == expected)
    }

    @Test("Ohne bekannte Gesamtgröße wartet der Decoder auf das Ende des Downloads")
    func unknownSizeWaitsForCompletion() async throws {
        let data = try Fixture.data("tone.mp3")
        let source = TrickleSource(data: data, initiallyAvailable: data.count / 2, announcesSize: false)
        let frames = Task {
            try await onThread {
                try decodeAll(AudioDecoder(source: source, fileExtension: "mp3")).count
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        // Bis hierher darf nichts hinter der geladenen Hälfte gelesen worden sein.
        #expect(source.highestRequestedByte <= Int64(data.count / 2))
        source.deliverAll()
        #expect(try await frames.value > 80_000)
    }

    @Test("Abbrechen weckt einen wartenden Decoder")
    func cancelWakesReader() async throws {
        let data = try Fixture.data("tone.flac")
        let source = TrickleSource(data: data, initiallyAvailable: data.count / 4)
        let result = Task {
            try await onThread {
                try decodeAll(AudioDecoder(source: source, fileExtension: "flac")).count
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        source.cancel()
        await #expect(throws: AudioDecoderError.source(.cancelled)) {
            _ = try await result.value
        }
    }
}
