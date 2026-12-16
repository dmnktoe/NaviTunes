import CryptoKit
import Foundation
import Testing
@testable import AudioEngine

/// Gegen den lokalen Testserver (`DevServer/run.sh`). Läuft nur, wenn dessen Zugangsdaten in der
/// Umgebung stehen (`DevServer/dev.env`).
@Suite("Testserver", .enabled(if: LiveServer.current != nil))
struct LiveServerTests {
    struct Song: Decodable, Sendable {
        var id: String
        var title: String
        var suffix: String
        var duration: Int?
    }

    private let server = LiveServer.current!
    private let session = URLSession(configuration: AudioPlayer.defaultConfiguration)

    private func songs() async throws -> [Song] {
        struct Envelope: Decodable {
            struct Response: Decodable {
                struct Result: Decodable { var song: [Song]? }
                var searchResult3: Result?
            }
            var response: Response
            enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
        }
        let url = server.url("search3", ["query": "", "songCount": "200", "artistCount": "0", "albumCount": "0"])
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(Envelope.self, from: data).response.searchResult3?.song ?? []
    }

    private func decode(_ url: URL, as fileExtension: String) async throws -> (frames: Int, rate: Double, level: Float) {
        let source = try ProgressiveDownload(request: URLRequest(url: url), session: session)
        return try await onThread {
            let decoder = try AudioDecoder(source: source, fileExtension: fileExtension)
            let samples = try decodeAll(decoder)
            return (samples.count, decoder.format.sampleRate, rms(samples))
        }
    }

    @Test("Lädt und dekodiert je einen Titel jedes Formats im Original")
    func originals() async throws {
        let songs = try await songs()
        let suffixes = Set(songs.map(\.suffix))
        #expect(suffixes.isSuperset(of: ["flac", "mp3", "m4a"]), "Testmediathek: \(suffixes.sorted())")

        for suffix in suffixes.sorted() where AudioFormats.isPlayable(fileExtension: suffix) {
            let song = try #require(songs.first { $0.suffix == suffix })
            let result = try await decode(server.url("stream", ["id": song.id, "format": "raw"]), as: suffix)
            let seconds = Double(result.frames) / result.rate
            #expect(abs(seconds - Double(song.duration ?? 0)) < 1.5, "\(song.title).\(suffix): \(seconds) s")
            #expect(result.level > 0.001, "\(song.title).\(suffix) ist still")
        }
    }

    @Test("Spielt eine vom Server umgewandelte Fassung, deren Größe vorher nicht feststeht")
    func transcoded() async throws {
        let songs = try await songs()
        let song = try #require(songs.first { $0.suffix == "opus" } ?? songs.first)
        let url = server.url("stream", ["id": song.id, "format": "mp3", "maxBitRate": "320"])
        let result = try await decode(url, as: "mp3")
        let seconds = Double(result.frames) / result.rate
        #expect(abs(seconds - Double(song.duration ?? 0)) < 1.5)
        #expect(result.level > 0.001)
    }

    @Test("Ein unbekannter Titel ergibt die Meldung des Servers")
    func missingSong() async throws {
        let source = try ProgressiveDownload(
            request: URLRequest(url: server.url("stream", ["id": "gibt-es-nicht", "format": "raw"])), session: session
        )
        do {
            _ = try await onThread { try source.size() }
            Issue.record("Der Abruf hätte scheitern müssen")
        } catch let error as AudioSourceError {
            switch error {
            case .server(let message): #expect(!message.isEmpty)
            case .http(let status): #expect(status == 404)
            default: Issue.record("Unerwarteter Fehler: \(error)")
            }
        }
    }
}

struct LiveServer: Sendable {
    var base: URL
    var user: String
    var password: String

    static let current: LiveServer? = {
        let environment = ProcessInfo.processInfo.environment
        guard let text = environment["NAVIDROME_TEST_URL"], let base = URL(string: text),
              let user = environment["NAVIDROME_TEST_USER"],
              let password = environment["NAVIDROME_TEST_PASSWORD"] else { return nil }
        return LiveServer(base: base, user: user, password: password)
    }()

    func url(_ endpoint: String, _ parameters: [String: String]) -> URL {
        let salt = "a1b2c3d4e5"
        let token = Insecure.MD5.hash(data: Data((password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
        var items = [
            URLQueryItem(name: "u", value: user), URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt), URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "NaviTunesTests"), URLQueryItem(name: "f", value: "json"),
        ]
        items += parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return base.appending(path: "rest/\(endpoint).view").appending(queryItems: items)
    }
}
