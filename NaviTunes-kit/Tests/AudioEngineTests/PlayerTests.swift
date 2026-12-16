import Foundation
import Testing
@testable import AudioEngine

/// Collects a player's events.
final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [AudioPlayer.Event] = []

    init(_ player: AudioPlayer) {
        Task { [self] in
            for await event in player.events {
                lock.withLock { events.append(event) }
            }
        }
    }

    var all: [AudioPlayer.Event] { lock.withLock { events } }

    func contains(_ event: AudioPlayer.Event) -> Bool { all.contains(event) }

    var failure: AudioPlayer.Failure? {
        for case .failed(_, let failure) in all { return failure }
        return nil
    }
}

/// These tests really play through the output device, but at zero volume. They only run with
/// `NAVITUNES_AUDIO_DEVICE_TESTS=1`, so that a normal test run doesn't touch the device.
@Suite("Player", .serialized, .enabled(if: ProcessInfo.processInfo.environment["NAVITUNES_AUDIO_DEVICE_TESTS"] == "1"))
struct PlayerTests {
    private func makePlayer() async -> (AudioPlayer, EventLog) {
        let player = AudioPlayer(configuration: StubServer.configuration)
        await player.setVolume(0)
        await player.setMetering(true)
        return (player, EventLog(player))
    }

    private func file(_ name: String) -> AudioPlayer.Item {
        AudioPlayer.Item(source: .file(Fixture.url(name)), fileExtension: URL(filePath: name).pathExtension)
    }

    @Test("Plays a file to the end and reports it", arguments: ["tone.flac", "tone.mp3", "tone.m4a", "tone.wav"])
    func playsToEnd(name: String) async throws {
        let (player, log) = await makePlayer()
        let clock = ContinuousClock()
        let start = clock.now
        await player.load(file(name), token: 7)

        #expect(await eventually { await player.snapshot().phase == .playing })
        let startup = clock.now - start
        var peak: Float = 0
        var positions: [TimeInterval] = []
        for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(100))
            let snapshot = await player.snapshot()
            peak = max(peak, snapshot.peak ?? 0)
            positions.append(snapshot.position)
        }
        // The test tones have an amplitude of 0.0625.
        #expect(peak > 0.03 && peak < 0.1, "no sound flows through the player")
        #expect(positions == positions.sorted())
        #expect((positions.last ?? 0) > 0.5)

        #expect(await eventually { log.contains(.finished(token: 7)) })
        let total = clock.now - start
        print("TIMING \(name): start after \(startup), end after \(total)")
        // Two seconds of music: the end must not take long to arrive.
        #expect(total < .seconds(3.5))
        let end = await player.snapshot()
        #expect(end.phase == .idle)
        #expect(abs(end.position - 2) < 0.15)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Pause keeps the position, resume continues there")
    func pauseAndResume() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.flac"), token: 1)
        #expect(await eventually { await player.snapshot().position > 0.5 })

        await player.pause()
        let paused = await player.snapshot()
        #expect(paused.phase == .paused)
        try await Task.sleep(for: .milliseconds(600))
        #expect(await player.snapshot().position == paused.position)

        await player.resume()
        #expect(await eventually { await player.snapshot().phase == .playing })
        try await Task.sleep(for: .milliseconds(500))
        let resumed = await player.snapshot().position
        #expect(resumed > paused.position + 0.3)
        #expect(resumed < paused.position + 0.9, "the pause must not be counted")
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Seeking jumps to the position, also while paused and past the end")
    func seeking() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.mp3"), token: 2)
        #expect(await eventually { await player.snapshot().phase == .playing })

        await player.seek(to: 12)
        #expect(await eventually { await player.snapshot().phase == .playing })
        try await Task.sleep(for: .milliseconds(400))
        let position = await player.snapshot().position
        #expect(position > 12.2 && position < 13)

        // While paused: the position applies at once, playback starts only after resuming.
        await player.pause()
        await player.seek(to: 3)
        try await Task.sleep(for: .milliseconds(300))
        let paused = await player.snapshot()
        #expect(paused.phase == .paused)
        #expect(paused.position == 3)
        await player.resume()
        #expect(await eventually { await player.snapshot().position > 3.2 })
        #expect(await player.snapshot().position < 4.5)

        // Back to the start.
        await player.seek(to: 0)
        try await Task.sleep(for: .milliseconds(400))
        #expect(await player.snapshot().position < 1)

        // Past the end: the song is over.
        await player.seek(to: 500)
        #expect(await eventually { log.contains(.finished(token: 2)) })
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Loads at a position without starting playback")
    func loadsPaused() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.flac"), token: 3, at: 8, playing: false)
        try await Task.sleep(for: .milliseconds(400))
        let snapshot = await player.snapshot()
        #expect(snapshot.phase == .paused)
        #expect(snapshot.position == 8)
        #expect((snapshot.peak ?? 0) == 0)

        await player.resume()
        #expect(await eventually { await player.snapshot().position > 8.3 })
        #expect(log.failure == nil)
        await player.stop()
        #expect(await player.snapshot() == .init(token: nil, phase: .idle, position: 0, downloaded: nil, peak: 0))
    }

    @Test("A new song replaces the current one without the old one lingering")
    func replacesTrack() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.flac"), token: 10)
        #expect(await eventually { await player.snapshot().position > 0.3 })
        await player.load(file("tone.wav"), token: 11)
        #expect(await eventually { log.contains(.finished(token: 11)) })
        #expect(abs(await player.snapshot().position - 2) < 0.15)
        #expect(!log.contains(.finished(token: 10)))
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Plays from the server while the file is still loading, and waits on a slow network")
    func playsWhileDownloading() async throws {
        let (player, log) = await makePlayer()
        // 20 seconds of music that arrive in about 3 seconds.
        let data = try Fixture.data("long.flac")
        let url = StubServer.serve(.init(data: data, chunk: 4_096, delay: 0.04))
        await player.load(.init(source: .remote(URLRequest(url: url)), fileExtension: "flac"), token: 4)

        #expect(await eventually(within: .seconds(2)) { await player.snapshot().phase == .playing })
        let early = await player.snapshot()
        #expect((early.downloaded ?? 1) < 0.6, "playback starts before everything has arrived")

        // Far ahead: nothing has loaded there yet. Core Audio may need the whole FLAC file before it can
        // seek, so this can take the full download (about 3 seconds), the rebuffer threshold and the last
        // 2 seconds of music; the CI machines are slow, hence the generous limit.
        await player.seek(to: 18)
        #expect(await eventually(within: .seconds(12)) { log.contains(.finished(token: 4)) })
        #expect(abs(await player.snapshot().position - 20) < 0.3)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Reports songs that can't be played")
    func failures() async throws {
        let (player, log) = await makePlayer()
        let noise = Data((0..<50_000).map { UInt8(truncatingIfNeeded: $0 &* 197 &+ 3) })
        let garbage = StubServer.serve(.init(data: noise))
        await player.load(.init(source: .remote(URLRequest(url: garbage)), fileExtension: "flac"), token: 5)
        #expect(await eventually { log.failure != nil })
        #expect(log.failure?.isUnsupportedFormat == true)
        #expect(await player.snapshot().phase == .idle)

        let (second, secondLog) = await makePlayer()
        let missing = StubServer.serve(.init(status: 404))
        await second.load(.init(source: .remote(URLRequest(url: missing)), fileExtension: "flac"), token: 6)
        #expect(await eventually { secondLog.failure != nil })
        #expect(secondLog.failure?.isUnsupportedFormat == false)
        #expect(secondLog.contains(.failed(token: 6, .init(message: AudioSourceError.http(statusCode: 404).localizedDescription, isUnsupportedFormat: false))))
    }

    // MARK: - Transitions

    @Test("The announced next song follows without a pause")
    func gaplessTransition() async throws {
        let (player, log) = await makePlayer()
        let clock = ContinuousClock()
        let start = clock.now
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2)

        #expect(await eventually { await player.snapshot().phase == .playing })
        let startup = clock.now - start
        #expect(await eventually(within: .seconds(5)) { log.contains(.advanced(token: 2)) })
        let advanced = clock.now - start
        let after = await player.snapshot()
        #expect(after.token == 2)
        #expect(after.phase == .playing)
        #expect(after.position < 0.4)

        #expect(await eventually(within: .seconds(5)) { log.contains(.finished(token: 2)) })
        let total = clock.now - start
        print("TIMING gapless: start after \(startup), change after \(advanced), end after \(total)")
        // Twice three seconds, without a pause in between.
        #expect(advanced - startup > .seconds(2.7) && advanced - startup < .seconds(3.4))
        #expect(total - startup > .seconds(5.7) && total - startup < .seconds(6.5))
        #expect(!log.contains(.finished(token: 1)))
        #expect(abs(await player.snapshot().position - 3) < 0.15)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Crossfade: the next song begins before the current one has ended")
    func crossfadeTransition() async throws {
        let (player, log) = await makePlayer()
        let clock = ContinuousClock()
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2, transition: .crossfade(1))
        #expect(await eventually { await player.snapshot().phase == .playing })
        let start = clock.now

        #expect(await eventually(within: .seconds(5)) { log.contains(.advanced(token: 2)) })
        let advanced = clock.now - start
        #expect(await eventually(within: .seconds(5)) { log.contains(.finished(token: 2)) })
        let total = clock.now - start
        print("TIMING crossfade: change after \(advanced), end after \(total)")
        // The change counts from the start of the fade, one second before the end of the first song.
        #expect(advanced > .seconds(1.7) && advanced < .seconds(2.4))
        #expect(total > .seconds(4.7) && total < .seconds(5.5))
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("A withdrawn announcement no longer applies; seeking keeps it")
    func withdrawAndSeekWithNext() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2)
        #expect(await eventually { await player.snapshot().position > 0.3 })
        await player.setNext(nil, token: 0)
        #expect(await eventually(within: .seconds(5)) { log.contains(.finished(token: 1)) })
        #expect(!log.contains(.advanced(token: 2)))

        let (second, secondLog) = await makePlayer()
        await second.load(file("gap-a.flac"), token: 3)
        await second.setNext(file("gap-b.flac"), token: 4)
        #expect(await eventually { await second.snapshot().position > 0.3 })
        await second.seek(to: 2.4)
        #expect(await eventually(within: .seconds(3)) { secondLog.contains(.advanced(token: 4)) })
        #expect(await second.snapshot().position < 0.5)
        // Seeking back in the new song stays in the new song.
        await second.seek(to: 2.5)
        #expect(await eventually(within: .seconds(3)) { secondLog.contains(.finished(token: 4)) })
        #expect(!secondLog.contains(.finished(token: 3)))
        #expect(secondLog.failure == nil)
        await player.stop()
        await second.stop()
    }

    @Test("Changing your mind just before the change: the last announced song plays")
    func replaceNextLate() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2)
        // At this point the transition is already mixed but not audible yet.
        #expect(await eventually { await player.snapshot().position > 2.2 })
        await player.setNext(file("tone.flac"), token: 3)
        #expect(await eventually(within: .seconds(4)) { log.contains(.advanced(token: 3)) })
        #expect(!log.contains(.advanced(token: 2)))
        #expect(await eventually(within: .seconds(4)) { log.contains(.finished(token: 3)) })
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Skipping to the preloaded song starts it from the beginning")
    func skipsToPreloaded() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2)
        #expect(await eventually { await player.snapshot().position > 0.4 })
        await player.load(file("gap-b.flac"), token: 2)
        #expect(await eventually { await player.snapshot().phase == .playing })
        let snapshot = await player.snapshot()
        #expect(snapshot.token == 2)
        #expect(snapshot.position < 0.5)
        #expect(await eventually(within: .seconds(5)) { log.contains(.finished(token: 2)) })
        #expect(!log.contains(.advanced(token: 2)))
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("If the next song can't be read, the current one plays to the end undisturbed")
    func brokenNext() async throws {
        let (player, log) = await makePlayer()
        let noise = Data((0..<50_000).map { UInt8(truncatingIfNeeded: $0 &* 197 &+ 3) })
        let garbage = StubServer.serve(.init(data: noise))
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(.init(source: .remote(URLRequest(url: garbage)), fileExtension: "flac"), token: 2)
        #expect(await eventually { log.failure != nil })
        #expect(log.all.contains { if case .failed(token: 2, _) = $0 { true } else { false } })
        #expect(await player.snapshot().token == 1)
        #expect(await eventually(within: .seconds(5)) { log.contains(.finished(token: 1)) })
        await player.stop()
    }

    // MARK: - Sound

    /// Highest level over half a second.
    private func peak(of player: AudioPlayer) async throws -> Float {
        _ = await player.snapshot()
        var peak: Float = 0
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(100))
            peak = max(peak, await player.snapshot().peak ?? 0)
        }
        return peak
    }

    @Test("Sound Check and equalizer change the level")
    func gainAndEqualizer() async throws {
        let (player, log) = await makePlayer()
        // The test tone has an amplitude of 0.25.
        await player.load(.init(source: .file(Fixture.url("gap-full.flac")), fileExtension: "flac", gain: 0.5), token: 1)
        #expect(await eventually { await player.snapshot().phase == .playing })
        let halved = try await peak(of: player)
        #expect(abs(halved - 0.125) < 0.01)

        await player.setGain(1, token: 1)
        try await Task.sleep(for: .milliseconds(1_800))
        let plain = try await peak(of: player)
        #expect(abs(plain - 0.25) < 0.02)

        // Preamp at −12 dB: a quarter.
        await player.setEqualizer(Equalizer(isEnabled: true, preamp: -12))
        try await Task.sleep(for: .milliseconds(300))
        let lowered = try await peak(of: player)
        #expect(abs(lowered - 0.0628) < 0.01)

        await player.setEqualizer(Equalizer(isEnabled: false, preamp: -12))
        try await Task.sleep(for: .milliseconds(300))
        let restored = try await peak(of: player)
        #expect(abs(restored - 0.25) < 0.02)
        print("LEVEL half \(halved), full \(plain), equalizer \(lowered), off again \(restored)")
        #expect(log.failure == nil)
        await player.stop()
    }
}
