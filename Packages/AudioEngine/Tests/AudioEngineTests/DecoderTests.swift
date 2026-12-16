import AVFoundation
import Foundation
import Testing
@testable import AudioEngine

@Suite("Decoder")
struct DecoderTests {
    /// The test tones: 2 seconds of a 440 Hz sine at half level, 44.1 kHz.
    static let tones: [(file: String, channels: UInt32, exact: Bool)] = [
        ("tone.flac", 2, true),
        ("tone.wav", 1, true),
        ("tone.mp3", 2, false),
        ("tone.m4a", 2, false),
        ("tone-faststart.m4a", 2, false),
    ]

    @Test("Reads all supported formats completely", arguments: tones.map(\.file))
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
            // Lossy formats add padding; it is no more than a few hundredths of a second.
            #expect(abs(samples.count - 88_200) < 3_000)
        }
        // Sine with a peak of 0.5 (ffmpeg generates it at 1/8 level, "volume=0.5" halves it).
        let level = rms(samples.dropFirst(4_410).dropLast(4_410))
        #expect(level > 0.02 && level < 0.4)
    }

    @Test("Seeking is sample-accurate", arguments: ["tone.flac", "tone.wav", "tone.mp3", "tone.m4a"])
    func seeks(file: String) throws {
        let ext = URL(filePath: file).pathExtension
        let whole = try decodeAll(AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext))

        let decoder = try AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext)
        try decoder.seek(toFrame: 44_100)
        let tail = try decodeAll(decoder)
        #expect(tail.count == whole.count - 44_100)
        // The same samples as when reading straight through (lossy decoders take a moment to settle).
        let reference = whole[(44_100 + 4_096)..<(44_100 + 8_192)]
        let got = tail[4_096..<8_192]
        let difference = zip(reference, got).map { abs($0 - $1) }.max() ?? 1
        #expect(difference < 0.01)

        // Going back to the start works as well.
        try decoder.seek(toFrame: 0)
        #expect(try decodeAll(decoder).count == whole.count)
    }

    @Test("Unknown data is rejected instead of played wrongly")
    func rejectsUnsupported() throws {
        #expect(!AudioFormats.isPlayable(fileExtension: "xyz"))
        #expect(!AudioFormats.isPlayable(fileExtension: ""))
        #expect(AudioFormats.isPlayable(fileExtension: "FLAC"))
        #expect(AudioFormats.isPlayable(fileExtension: "mp3"))

        let noise = Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ 7) })
        #expect(throws: AudioDecoderError.self) {
            _ = try AudioDecoder(source: TrickleSource(data: noise, initiallyAvailable: noise.count), fileExtension: "xyz")
        }
        // Even with a wrong extension: the content decides.
        #expect(throws: AudioDecoderError.self) {
            _ = try AudioDecoder(source: TrickleSource(data: noise, initiallyAvailable: noise.count), fileExtension: "flac")
        }
    }

    /// FLAC, WAV and M4A with the table of contents at the start only need the beginning of the file.
    @Test("Starts playing before the file has fully loaded", arguments: ["long.flac", "long-faststart.m4a", "tone.wav"])
    func startsBeforeDownloadCompletes(file: String) async throws {
        let data = try Fixture.data(file)
        let ext = URL(filePath: file).pathExtension
        // Only the first quarter has arrived.
        let source = TrickleSource(data: data, initiallyAvailable: data.count / 4)
        // Safety net: if the decoder wants more after all, the test doesn't hang but fails below.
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
        #expect(source.highestRequestedByte <= Int64(data.count / 4), "reads up to byte \(source.highestRequestedByte) of \(data.count)")
    }

    /// MP3, Ogg and M4A with the table of contents at the end look at the end of the file when opening.
    /// `ProgressiveDownload` fetches the end ahead for that; here it is enough that start and end together suffice.
    @Test("Some formats additionally need only the end of the file", arguments: ["long.mp3", "long-plain.mp3", "long.m4a", "long-alac.m4a"])
    func startsWithHeadAndTail(file: String) async throws {
        try #require(AudioFormats.isPlayable(fileExtension: URL(filePath: file).pathExtension))
        let data = try Fixture.data(file)
        let ext = URL(filePath: file).pathExtension
        // Half instead of a quarter, because the decoder reads in 64 KB blocks and the test file is small.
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
        #expect(source.availableBytes == head, "couldn't do without the rest of the file")
    }

    /// macOS now reads Opus itself. When opening, though, it goes through the whole file, so playback
    /// starts only once it has fully loaded.
    @Test("Opus plays directly where macOS supports it")
    func opus() throws {
        print("Playable extensions according to macOS: \(AudioFormats.playableExtensions.sorted().joined(separator: " "))")
        try #require(AudioFormats.isPlayable(fileExtension: "opus"))
        let decoder = try AudioDecoder(source: FileByteSource(url: Fixture.url("long.opus")), fileExtension: "opus")
        #expect(decoder.format.sampleRate == 48_000)
        let samples = try decodeAll(decoder)
        #expect(abs(samples.count - 960_000) < 3_000)
        // ffmpeg's sine has one eighth of full scale, halved again here: RMS 0.044.
        #expect(abs(rms(samples) - 0.044) < 0.005)
    }

    @Test("Delivers the same from trickling data as from the complete file", arguments: ["tone.flac", "tone.mp3", "tone.m4a"])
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

    @Test("Without a known total size the decoder waits for the download to finish")
    func unknownSizeWaitsForCompletion() async throws {
        let data = try Fixture.data("tone.mp3")
        let source = TrickleSource(data: data, initiallyAvailable: data.count / 2, announcesSize: false)
        let frames = Task {
            try await onThread {
                try decodeAll(AudioDecoder(source: source, fileExtension: "mp3")).count
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        // Up to here nothing past the loaded half may have been read.
        #expect(source.highestRequestedByte <= Int64(data.count / 2))
        source.deliverAll()
        #expect(try await frames.value > 80_000)
    }

    @Test("Canceling wakes a waiting decoder")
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
