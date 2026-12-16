import Foundation
import Testing
@testable import AudioEngine

/// Sammelt die Meldungen eines Players.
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

/// Diese Tests spielen wirklich über das Ausgabegerät, aber mit Lautstärke null. Sie laufen nur mit
/// `NAVITUNES_AUDIO_DEVICE_TESTS=1`, damit ein normaler Testlauf das Gerät nicht anfasst.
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

    @Test("Spielt eine Datei bis zum Ende und meldet es", arguments: ["tone.flac", "tone.mp3", "tone.m4a", "tone.wav"])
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
        // Die Testtöne haben einen Ausschlag von 0,0625.
        #expect(peak > 0.03 && peak < 0.1, "es fließt kein Ton durch den Player")
        #expect(positions == positions.sorted())
        #expect((positions.last ?? 0) > 0.5)

        #expect(await eventually { log.contains(.finished(token: 7)) })
        let total = clock.now - start
        print("ZEIT \(name): Start nach \(startup), Ende nach \(total)")
        // Zwei Sekunden Musik: Das Ende darf nicht lange auf sich warten lassen.
        #expect(total < .seconds(3.5))
        let end = await player.snapshot()
        #expect(end.phase == .idle)
        #expect(abs(end.position - 2) < 0.15)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Pause hält die Stelle, Fortsetzen macht dort weiter")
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
        #expect(resumed < paused.position + 0.9, "die Pause darf nicht mitgezählt werden")
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Spulen springt an die Stelle, auch in der Pause und über das Ende hinaus")
    func seeking() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("long.mp3"), token: 2)
        #expect(await eventually { await player.snapshot().phase == .playing })

        await player.seek(to: 12)
        #expect(await eventually { await player.snapshot().phase == .playing })
        try await Task.sleep(for: .milliseconds(400))
        let position = await player.snapshot().position
        #expect(position > 12.2 && position < 13)

        // In der Pause: Die Stelle gilt sofort, gespielt wird erst nach dem Fortsetzen.
        await player.pause()
        await player.seek(to: 3)
        try await Task.sleep(for: .milliseconds(300))
        let paused = await player.snapshot()
        #expect(paused.phase == .paused)
        #expect(paused.position == 3)
        await player.resume()
        #expect(await eventually { await player.snapshot().position > 3.2 })
        #expect(await player.snapshot().position < 4.5)

        // Zurück an den Anfang.
        await player.seek(to: 0)
        try await Task.sleep(for: .milliseconds(400))
        #expect(await player.snapshot().position < 1)

        // Hinter das Ende: Der Titel ist vorbei.
        await player.seek(to: 500)
        #expect(await eventually { log.contains(.finished(token: 2)) })
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Lädt an einer Stelle, ohne loszuspielen")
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

    @Test("Ein neuer Titel ersetzt den laufenden, ohne dass der alte nachklingt")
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

    @Test("Spielt vom Server, während die Datei noch lädt, und wartet bei langsamem Netz")
    func playsWhileDownloading() async throws {
        let (player, log) = await makePlayer()
        // 20 Sekunden Musik, die in etwa 3 Sekunden eintreffen.
        let data = try Fixture.data("long.flac")
        let url = StubServer.serve(.init(data: data, chunk: 4_096, delay: 0.04))
        await player.load(.init(source: .remote(URLRequest(url: url)), fileExtension: "flac"), token: 4)

        #expect(await eventually(within: .seconds(2)) { await player.snapshot().phase == .playing })
        let early = await player.snapshot()
        #expect((early.downloaded ?? 1) < 0.6, "gespielt wird, bevor alles da ist")

        // Weit nach vorn: Dort ist noch nichts geladen.
        await player.seek(to: 18)
        #expect(await eventually(within: .seconds(6)) { log.contains(.finished(token: 4)) })
        #expect(abs(await player.snapshot().position - 20) < 0.3)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Meldet Titel, die sich nicht abspielen lassen")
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

    // MARK: - Übergänge

    @Test("Der angekündigte nächste Titel schließt ohne Pause an")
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
        print("ZEIT lückenlos: Start nach \(startup), Wechsel nach \(advanced), Ende nach \(total)")
        // Zweimal drei Sekunden, ohne Pause dazwischen.
        #expect(advanced - startup > .seconds(2.7) && advanced - startup < .seconds(3.4))
        #expect(total - startup > .seconds(5.7) && total - startup < .seconds(6.5))
        #expect(!log.contains(.finished(token: 1)))
        #expect(abs(await player.snapshot().position - 3) < 0.15)
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Überblenden: Der nächste Titel beginnt, bevor der laufende zu Ende ist")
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
        print("ZEIT Überblenden: Wechsel nach \(advanced), Ende nach \(total)")
        // Der Wechsel gilt ab dem Beginn der Blende, eine Sekunde vor dem Ende des ersten Titels.
        #expect(advanced > .seconds(1.7) && advanced < .seconds(2.4))
        #expect(total > .seconds(4.7) && total < .seconds(5.5))
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Eine zurückgenommene Ankündigung gilt nicht mehr; Spulen behält sie")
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
        // Zurückspulen im neuen Titel bleibt im neuen Titel.
        await second.seek(to: 2.5)
        #expect(await eventually(within: .seconds(3)) { secondLog.contains(.finished(token: 4)) })
        #expect(!secondLog.contains(.finished(token: 3)))
        #expect(secondLog.failure == nil)
        await player.stop()
        await second.stop()
    }

    @Test("Kurz vor dem Wechsel noch umentscheiden: Es kommt der zuletzt angekündigte Titel")
    func replaceNextLate() async throws {
        let (player, log) = await makePlayer()
        await player.load(file("gap-a.flac"), token: 1)
        await player.setNext(file("gap-b.flac"), token: 2)
        // Zu diesem Zeitpunkt ist der Übergang schon gemischt, aber noch nicht zu hören.
        #expect(await eventually { await player.snapshot().position > 2.2 })
        await player.setNext(file("tone.flac"), token: 3)
        #expect(await eventually(within: .seconds(4)) { log.contains(.advanced(token: 3)) })
        #expect(!log.contains(.advanced(token: 2)))
        #expect(await eventually(within: .seconds(4)) { log.contains(.finished(token: 3)) })
        #expect(log.failure == nil)
        await player.stop()
    }

    @Test("Weiterschalten zum vorgeladenen Titel beginnt ihn von vorn")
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

    @Test("Lässt sich der nächste Titel nicht lesen, läuft der jetzige ungestört zu Ende")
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

    // MARK: - Klang

    /// Höchster Pegel über eine halbe Sekunde.
    private func peak(of player: AudioPlayer) async throws -> Float {
        _ = await player.snapshot()
        var peak: Float = 0
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(100))
            peak = max(peak, await player.snapshot().peak ?? 0)
        }
        return peak
    }

    @Test("Lautstärkeanpassung und Equalizer verändern den Pegel")
    func gainAndEqualizer() async throws {
        let (player, log) = await makePlayer()
        // Der Testton hat einen Ausschlag von 0,25.
        await player.load(.init(source: .file(Fixture.url("gap-full.flac")), fileExtension: "flac", gain: 0.5), token: 1)
        #expect(await eventually { await player.snapshot().phase == .playing })
        let halved = try await peak(of: player)
        #expect(abs(halved - 0.125) < 0.01)

        await player.setGain(1, token: 1)
        try await Task.sleep(for: .milliseconds(1_800))
        let plain = try await peak(of: player)
        #expect(abs(plain - 0.25) < 0.02)

        // Vorverstärker auf −12 dB: ein Viertel.
        await player.setEqualizer(Equalizer(isEnabled: true, preamp: -12))
        try await Task.sleep(for: .milliseconds(300))
        let lowered = try await peak(of: player)
        #expect(abs(lowered - 0.0628) < 0.01)

        await player.setEqualizer(Equalizer(isEnabled: false, preamp: -12))
        try await Task.sleep(for: .milliseconds(300))
        let restored = try await peak(of: player)
        #expect(abs(restored - 0.25) < 0.02)
        print("PEGEL halb \(halved), voll \(plain), Equalizer \(lowered), wieder aus \(restored)")
        #expect(log.failure == nil)
        await player.stop()
    }
}
