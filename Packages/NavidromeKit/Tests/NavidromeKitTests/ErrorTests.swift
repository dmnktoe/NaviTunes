import Foundation
import Testing
@testable import NavidromeKit

@Suite("Fehlerbehandlung")
struct ErrorTests {
    @Test("Falsches Passwort")
    func wrongPassword() async throws {
        let (client, _) = try TestServer.client(fixture: "error-wrong-password")
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        guard case .api(let apiError) = error else {
            Issue.record("Erwartet: .api, bekommen: \(error)")
            return
        }
        #expect(apiError.code == 40)
        #expect(apiError.kind == .wrongCredentials)
        #expect(error.isAuthenticationFailure)
        #expect(!error.isConnectivityProblem)
        #expect(error.errorDescription == "Benutzername oder Passwort ist falsch.")
    }

    @Test("Album nicht gefunden")
    func notFound() async throws {
        let (client, _) = try TestServer.client(fixture: "error-not-found")
        let error = try await #require(throws: NavidromeError.self) { try await client.album(id: "x") }
        #expect(error == .api(SubsonicAPIError(code: 70, message: "Album not found")))
        #expect(!error.isAuthenticationFailure)
    }

    @Test("Proxy-Fehler ohne Subsonic-Antwort")
    func httpError() async throws {
        let (client, _) = TestServer.client { _ in
            .init(data: Data("<html>Bad Gateway</html>".utf8), status: 502, contentType: "text/html")
        }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error == .http(statusCode: 502))
        #expect(error.isConnectivityProblem)
    }

    @Test("Subsonic-Fehler hat Vorrang vor dem HTTP-Status")
    func apiErrorWithHTTPStatus() async throws {
        let data = try Fixture.data("error-wrong-password")
        let (client, _) = TestServer.client { _ in .init(data: data, status: 401) }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error.isAuthenticationFailure)
    }

    @Test("Kein Navidrome-Server (HTML mit Status 200)")
    func notASubsonicServer() async throws {
        let (client, _) = TestServer.client { _ in
            .init(data: Data("<html>Willkommen</html>".utf8), contentType: "text/html")
        }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        guard case .decoding(let endpoint, _) = error else {
            Issue.record("Erwartet: .decoding, bekommen: \(error)")
            return
        }
        #expect(endpoint == "ping")
    }

    @Test("Zeitüberschreitung")
    func timeout() async throws {
        let (client, _) = TestServer.client { _ in throw URLError(.timedOut) }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error == .transport(.timedOut))
        #expect(error.isConnectivityProblem)
    }

    @Test("Abbruch wird als CancellationError gemeldet, nicht als Netzwerkfehler")
    func cancellation() async throws {
        let (client, _) = TestServer.client { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) { try await client.ping() }
    }

    @Test("Antwort ohne die erwarteten Daten")
    func missingPayload() async throws {
        let (client, _) = try TestServer.client(fixture: "ping")
        let error = try await #require(throws: NavidromeError.self) { try await client.album(id: "x") }
        #expect(error == .missingPayload(endpoint: "getAlbum"))
    }

    @Test("Cover: Bilddaten werden durchgereicht")
    func coverArt() async throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let (client, transport) = TestServer.client { _ in .init(data: jpeg, contentType: "image/jpeg") }
        #expect(try await client.coverArt(id: "al-1", size: 300) == jpeg)
        #expect(transport.recorded.first?.url?.lastPathComponent == "getCoverArt.view")
    }

    @Test("Cover: Fehler kommt als JSON statt als Bild")
    func coverArtError() async throws {
        let data = try Fixture.data("error-not-found")
        let (client, _) = TestServer.client { _ in .init(data: data) }
        let error = try await #require(throws: NavidromeError.self) { try await client.coverArt(id: "gibt-es-nicht") }
        #expect(error == .api(SubsonicAPIError(code: 70, message: "Album not found")))
    }
}
