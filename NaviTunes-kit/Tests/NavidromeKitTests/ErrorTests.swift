import Foundation
import Testing
@testable import NavidromeKit

@Suite("Error handling")
struct ErrorTests {
    @Test("Wrong password")
    func wrongPassword() async throws {
        let (client, _) = try TestServer.client(fixture: "error-wrong-password")
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        guard case .api(let apiError) = error else {
            Issue.record("Expected .api, got \(error)")
            return
        }
        #expect(apiError.code == 40)
        #expect(apiError.kind == .wrongCredentials)
        #expect(error.isAuthenticationFailure)
        #expect(!error.isConnectivityProblem)
        #expect(error.errorDescription == "The user name or password is incorrect.")
    }

    @Test("Album not found")
    func notFound() async throws {
        let (client, _) = try TestServer.client(fixture: "error-not-found")
        let error = try await #require(throws: NavidromeError.self) { try await client.album(id: "x") }
        #expect(error == .api(SubsonicAPIError(code: 70, message: "Album not found")))
        #expect(!error.isAuthenticationFailure)
    }

    @Test("Proxy error without a Subsonic response")
    func httpError() async throws {
        let (client, _) = TestServer.client { _ in
            .init(data: Data("<html>Bad Gateway</html>".utf8), status: 502, contentType: "text/html")
        }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error == .http(statusCode: 502))
        #expect(error.isConnectivityProblem)
    }

    @Test("Subsonic error takes precedence over the HTTP status")
    func apiErrorWithHTTPStatus() async throws {
        let data = try Fixture.data("error-wrong-password")
        let (client, _) = TestServer.client { _ in .init(data: data, status: 401) }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error.isAuthenticationFailure)
    }

    @Test("Not a Navidrome server (HTML with status 200)")
    func notASubsonicServer() async throws {
        let (client, _) = TestServer.client { _ in
            .init(data: Data("<html>Welcome</html>".utf8), contentType: "text/html")
        }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        guard case .decoding(let endpoint, _) = error else {
            Issue.record("Expected .decoding, got \(error)")
            return
        }
        #expect(endpoint == "ping")
    }

    @Test("Timeout")
    func timeout() async throws {
        let (client, _) = TestServer.client { _ in throw URLError(.timedOut) }
        let error = try await #require(throws: NavidromeError.self) { try await client.ping() }
        #expect(error == .transport(.timedOut))
        #expect(error.isConnectivityProblem)
    }

    @Test("Cancellation is reported as CancellationError, not as a network error")
    func cancellation() async throws {
        let (client, _) = TestServer.client { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) { try await client.ping() }
    }

    @Test("Response without the expected data")
    func missingPayload() async throws {
        let (client, _) = try TestServer.client(fixture: "ping")
        let error = try await #require(throws: NavidromeError.self) { try await client.album(id: "x") }
        #expect(error == .missingPayload(endpoint: "getAlbum"))
    }

    @Test("Cover: image data is passed through")
    func coverArt() async throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let (client, transport) = TestServer.client { _ in .init(data: jpeg, contentType: "image/jpeg") }
        #expect(try await client.coverArt(id: "al-1", size: 300) == jpeg)
        #expect(transport.recorded.first?.url?.lastPathComponent == "getCoverArt.view")
    }

    @Test("Cover: error arrives as JSON instead of an image")
    func coverArtError() async throws {
        let data = try Fixture.data("error-not-found")
        let (client, _) = TestServer.client { _ in .init(data: data) }
        let error = try await #require(throws: NavidromeError.self) { try await client.coverArt(id: "does-not-exist") }
        #expect(error == .api(SubsonicAPIError(code: 70, message: "Album not found")))
    }
}

