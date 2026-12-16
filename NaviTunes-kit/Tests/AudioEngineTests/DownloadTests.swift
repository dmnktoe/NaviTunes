import Foundation
import Testing
@testable import AudioEngine

@Suite("Download")
struct DownloadTests {
    private let session = URLSession(configuration: StubServer.configuration)

    private func bytes(_ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: ($0 &* 31) ^ ($0 >> 8)) })
    }

    private func read(_ source: ProgressiveDownload, at offset: Int, count: Int) async throws -> Data {
        try await onThread {
            var data = Data(count: count)
            let length = try data.withUnsafeMutableBytes { try source.read(at: Int64(offset), into: $0.baseAddress!, count: count) }
            return data.prefix(length)
        }
    }

    @Test("Delivers the beginning while the rest is still loading")
    func deliversWhileLoading() async throws {
        let data = bytes(200_000)
        let url = StubServer.serve(.init(data: data, delay: 0.01))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)

        #expect(try await read(source, at: 0, count: 4_096) == data.prefix(4_096))
        #expect(try await onThread { try source.size() } == 200_000)
        let fraction = try #require(source.availableFraction)
        #expect(fraction < 1, "the download takes about half a second")

        // In the end everything has arrived and is correct.
        #expect(try await read(source, at: 150_000, count: 50_000) == data.suffix(50_000))
        #expect(await eventually { source.availableFraction == 1 })
        // Past the end there is only what exists.
        #expect(try await read(source, at: 199_990, count: 100).count == 10)
        #expect(try await read(source, at: 200_000, count: 100).isEmpty)
    }

    @Test("Fetches a distant position with a range request instead of waiting for everything")
    func fetchesAhead() async throws {
        let data = bytes(400_000)
        // The main download takes about two seconds.
        let url = StubServer.serve(.init(data: data, delay: 0.02))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, skipThreshold: 16_000)

        let clock = ContinuousClock()
        let start = clock.now
        let tail = try await read(source, at: 399_872, count: 128)
        #expect(tail == data.suffix(128))
        #expect(clock.now - start < .seconds(1))
        #expect(StubServer.ranges(for: url) == [nil, "bytes=399872-"])

        // Seeking to the middle: a new range request, then reading continues sequentially from there.
        #expect(try await read(source, at: 250_000, count: 8_192) == data[250_000..<258_192])
        #expect(try await read(source, at: 258_192, count: 8_192) == data[258_192..<266_384])
        #expect(clock.now - start < .seconds(1.5))
        #expect(StubServer.ranges(for: url).count == 3)

        // The beginning still comes from the main download.
        #expect(try await read(source, at: 0, count: 1_000) == data.prefix(1_000))
        source.cancel()
    }

    @Test("Nearby positions wait for the main download")
    func nearbyReadsWait() async throws {
        let data = bytes(60_000)
        let url = StubServer.serve(.init(data: data, delay: 0.002))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        #expect(try await read(source, at: 59_000, count: 1_000) == data.suffix(1_000))
        #expect(StubServer.ranges(for: url) == [nil])
    }

    @Test("Also copes with a server that doesn't support range requests")
    func serverWithoutRanges() async throws {
        let data = bytes(120_000)
        let url = StubServer.serve(.init(data: data, supportsRanges: false, delay: 0.002))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, skipThreshold: 8_000)
        #expect(try await read(source, at: 119_000, count: 1_000) == data.suffix(1_000))
        #expect(try await read(source, at: 60_000, count: 1_000) == data[60_000..<61_000])
        // Exactly one attempt; after that it doesn't ask again.
        #expect(StubServer.ranges(for: url).count == 2)
    }

    @Test("Without a stated size, the size is known only at the end")
    func unknownLength() async throws {
        let data = bytes(50_000)
        let url = StubServer.serve(.init(data: data, announcesLength: false, delay: 0.005))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, skipThreshold: 1_000)
        #expect(source.availableFraction == nil)
        #expect(try await read(source, at: 0, count: 100) == data.prefix(100))
        #expect(try await onThread { try source.size() } == 50_000)
        #expect(source.availableFraction == 1)
        #expect(StubServer.ranges(for: url) == [nil])
    }

    @Test("Reports HTTP errors")
    func httpError() async throws {
        let url = StubServer.serve(.init(data: Data("nope".utf8), status: 404, contentType: "text/plain"))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        await #expect(throws: AudioSourceError.http(statusCode: 404)) {
            _ = try await onThread { try source.size() }
        }
    }

    @Test("Reads the server's error message instead of treating it as music")
    func subsonicError() async throws {
        let body = #"{"subsonic-response":{"status":"failed","error":{"code":70,"message":"Song not found"}}}"#
        let url = StubServer.serve(.init(data: Data(body.utf8), contentType: "application/json"))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        await #expect(throws: AudioSourceError.server("Song not found")) {
            _ = try await read(source, at: 0, count: 10)
        }
    }

    @Test("A connection that ends early without saying so is resumed where it ended")
    func truncated() async throws {
        let data = bytes(40_000)
        // Every answer ends after 10,000 bytes.
        let url = StubServer.serve(.init(data: data, truncatedAt: 10_000))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, retryDelays: [0.01, 0.01])
        #expect(try await read(source, at: 0, count: 40_000) == data)
        // Every attempt brought something new, so two pauses are enough for three attempts.
        #expect(StubServer.ranges(for: url) == [nil, "bytes=10000-", "bytes=20000-", "bytes=30000-"])
        #expect(await eventually { source.availableFraction == 1 })
    }

    @Test("Resumes after a network error from the first missing byte; readers keep waiting meanwhile")
    func resumesAfterError() async throws {
        let data = bytes(100_000)
        let url = StubServer.serve(.init(
            data: data, delay: 0.002, truncatedAt: 30_000, failure: .networkConnectionLost, brokenRequests: 1
        ))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, retryDelays: [0.3])
        // This position lies behind the break: the reader waits through the pause instead of failing.
        #expect(try await read(source, at: 60_000, count: 1_000) == data[60_000..<61_000])
        #expect(await eventually { source.availableFraction == 1 })
        #expect(try await read(source, at: 0, count: 100_000) == data)
        #expect(StubServer.ranges(for: url) == [nil, "bytes=30000-"])
        #expect(StubServer.delivered(for: url) == 100_000)
    }

    @Test("Resumes also when the server answers the range request with the whole file")
    func resumesWithoutRanges() async throws {
        let data = bytes(80_000)
        let url = StubServer.serve(.init(
            data: data, supportsRanges: false, truncatedAt: 25_000, failure: .networkConnectionLost, brokenRequests: 1
        ))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, retryDelays: [0.01])
        #expect(try await read(source, at: 0, count: 80_000) == data)
        #expect(await eventually { source.availableFraction == 1 })
        // A server that never offered ranges may get a plain second request; either way the start
        // comes a second time and is skipped.
        #expect(StubServer.ranges(for: url).count == 2)
        #expect(StubServer.delivered(for: url) == 25_000 + 80_000)
    }

    @Test("Gives up after the last attempt; what arrived stays readable")
    func givesUp() async throws {
        let data = bytes(50_000)
        // The pause between portions matters: when the stub sends the data and the error in the same
        // instant, URLSession drops what it hadn't handed on yet, and nothing reaches the file.
        let url = StubServer.serve(.init(
            data: data, delay: 0.02, truncatedAt: 10_000, failure: .networkConnectionLost, offline: 1..<100
        ))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, retryDelays: [0.01, 0.02, 0.04])
        // URLSession may still hold the last few bytes before the break when the error arrives, so
        // only what is certainly on disk is read back.
        do {
            #expect(try await read(source, at: 0, count: 8_000) == data.prefix(8_000))
        } catch {
            Issue.record("Reading the start failed: \(error); available \(source.availableFraction)")
        }
        await #expect(throws: AudioSourceError.network(.notConnectedToInternet)) {
            _ = try await read(source, at: 10_000, count: 100)
        }
        let ranges = StubServer.ranges(for: url)
        #expect(ranges.count == 4)
        #expect(ranges.dropFirst().allSatisfy { $0?.hasPrefix("bytes=") == true })
        do {
            #expect(try await read(source, at: 5_000, count: 1_000) == data[5_000..<6_000])
        } catch {
            Issue.record("Reading after giving up failed: \(error); available \(source.availableFraction)")
        }
    }

    @Test("Once the main download reaches a section fetched ahead, nothing is loaded twice")
    func adoptsCompletedAhead() async throws {
        let data = bytes(400_000)
        // The main download takes about 0.4 seconds; the section at the end arrives long before it gets there.
        let url = StubServer.serve(.init(data: data, delay: 0.004))
        let source = try ProgressiveDownload(
            request: URLRequest(url: url), session: session, skipThreshold: 16_000, maximumWait: .infinity
        )
        #expect(try await read(source, at: 350_000, count: 100) == data[350_000..<350_100])
        #expect(await eventually { source.availableFraction == 1 })
        #expect(try await read(source, at: 0, count: 400_000) == data)
        #expect(StubServer.ranges(for: url) == [nil, "bytes=350000-"])
        // Give or take the portions underway when the main download stopped.
        #expect(StubServer.delivered(for: url) <= 400_000 + 4 * 4_096)
    }

    @Test("A range request still underway continues as the main download")
    func adoptsRunningAhead() async throws {
        let data = bytes(400_000)
        // The range request is slow: when the main download gets there, most of its section is still missing.
        let url = StubServer.serve(.init(data: data, delay: 0.004, rangeDelay: 0.03))
        let source = try ProgressiveDownload(
            request: URLRequest(url: url), session: session, skipThreshold: 16_000, maximumWait: .infinity
        )
        #expect(try await read(source, at: 300_000, count: 100) == data[300_000..<300_100])
        #expect(await eventually(within: .seconds(8)) { source.availableFraction == 1 })
        #expect(try await read(source, at: 0, count: 400_000) == data)
        #expect(StubServer.ranges(for: url) == [nil, "bytes=300000-"])
        #expect(StubServer.delivered(for: url) <= 400_000 + 4 * 4_096)
    }

    @Test("Fetches ahead also below the threshold when the main download is too slow to get there soon")
    func fetchesAheadWhenSlow() async throws {
        let data = bytes(300_000)
        // About 100 KB per second: the main download would need more than two seconds.
        let url = StubServer.serve(.init(data: data, delay: 0.04))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        let clock = ContinuousClock()
        let start = clock.now
        #expect(try await read(source, at: 250_000, count: 1_000) == data[250_000..<251_000])
        #expect(clock.now - start < .seconds(1))
        #expect(StubServer.ranges(for: url) == [nil, "bytes=250000-"])
        source.cancel()
    }

    @Test("Interrupting wakes a waiting reader, and only one")
    func interrupt() async throws {
        let data = bytes(100_000)
        let url = StubServer.serve(.init(data: data, delay: 0.02))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, maximumWait: .infinity)
        let reader = Task { try await read(source, at: 90_000, count: 100) }
        try await Task.sleep(for: .milliseconds(100))
        source.interrupt()
        await #expect(throws: AudioSourceError.interrupted) { _ = try await reader.value }

        // With a wake-up pending, data that is already here is read as usual ...
        source.interrupt()
        #expect(try await read(source, at: 0, count: 100) == data.prefix(100))
        // ... the next read that would have to wait uses it up, and the one after that waits normally.
        await #expect(throws: AudioSourceError.interrupted) {
            _ = try await read(source, at: 95_000, count: 100)
        }
        #expect(try await read(source, at: 95_000, count: 100) == data[95_000..<95_100])
    }

    @Test("Canceling wakes waiting readers")
    func cancel() async throws {
        // Without ranges the reader can only wait for the main download, which takes over a second.
        let url = StubServer.serve(.init(data: bytes(100_000), supportsRanges: false, delay: 0.05))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        let reader = Task { try await read(source, at: 90_000, count: 100) }
        try await Task.sleep(for: .milliseconds(100))
        source.cancel()
        await #expect(throws: AudioSourceError.cancelled) { _ = try await reader.value }
    }

    @Test("Decoder and download together: same music as from the file", arguments: ["long.flac", "long.mp3", "long.m4a", "long-alac.m4a"])
    func decodesWhileDownloading(file: String) async throws {
        let ext = URL(filePath: file).pathExtension
        let expected = try decodeAll(AudioDecoder(source: FileByteSource(url: Fixture.url(file)), fileExtension: ext))
        let url = StubServer.serve(.init(data: try Fixture.data(file), chunk: 8_192, delay: 0.001))
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session, skipThreshold: 32_000)
        let got = try await onThread {
            try decodeAll(AudioDecoder(source: source, fileExtension: ext))
        }
        #expect(got == expected)
    }
}
