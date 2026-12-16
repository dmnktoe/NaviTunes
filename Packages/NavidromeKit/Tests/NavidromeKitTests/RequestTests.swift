import Foundation
import Testing
@testable import NavidromeKit

@Suite("Anmeldung und URLs")
struct RequestTests {
    @Test("Token entspricht dem Beispiel aus der Subsonic-Dokumentation")
    func tokenVector() {
        #expect(Authentication.token(password: "sesame", salt: "c19b2d") == "26719a1196d2a940705a59634eb18eab")
    }

    @Test("Salt ist zufällig und hexadezimal")
    func salt() {
        let first = Authentication.makeSalt()
        #expect(first.count == 12)
        let isHex = first.allSatisfy { $0.isHexDigit }
        #expect(isHex)
        #expect(first != Authentication.makeSalt())
    }

    @Test("Jede Anfrage trägt Anmeldung, Version, Client und Format, aber nie das Passwort")
    func commonParameters() async throws {
        let (client, transport) = try TestServer.client(fixture: "ping")
        try await client.ping()

        let request = try #require(transport.recorded.first)
        #expect(request.url?.path() == "/rest/ping.view")
        #expect(request.httpMethod == "GET")
        let parameters = request.parameters
        #expect(parameters["u"] == ["anna"])
        #expect(parameters["t"] == ["26719a1196d2a940705a59634eb18eab"])
        #expect(parameters["s"] == ["c19b2d"])
        #expect(parameters["v"] == ["1.16.1"])
        #expect(parameters["c"] == ["NaviTunes"])
        #expect(parameters["f"] == ["json"])
        #expect(request.url?.absoluteString.contains("sesame") == false)
    }

    @Test("API-Schlüssel ersetzt Benutzer, Token und Salt")
    func apiKey() async throws {
        let configuration = ServerConfiguration(
            baseURL: URL(string: "https://musik.example.com")!,
            credentials: .apiKey("geheim-123")
        )
        let data = try Fixture.data("ping")
        let (client, transport) = TestServer.client(configuration: configuration) { _ in .init(data: data) }
        try await client.ping()

        let parameters = try #require(transport.recorded.first).parameters
        #expect(parameters["apiKey"] == ["geheim-123"])
        #expect(parameters["u"] == nil)
        #expect(parameters["t"] == nil)
        #expect(parameters["s"] == nil)
    }

    @Test("Ein Pfad in der Server-Adresse bleibt erhalten")
    func basePath() {
        let configuration = ServerConfiguration(
            baseURL: URL(string: "https://example.com/musik")!, username: "a", password: "b"
        )
        let client = SubsonicClient(configuration: configuration)
        #expect(client.coverArtURL(id: "al-1").path() == "/musik/rest/getCoverArt.view")
    }

    @Test("Sonderzeichen im Suchtext kommen unverändert beim Server an")
    func specialCharacters() async throws {
        let (client, transport) = try TestServer.client(fixture: "search3-empty")
        _ = try await client.search("C++ & Öl=100%; ja?")

        let request = try #require(transport.recorded.first)
        #expect(request.parameters["query"] == ["C++ & Öl=100%; ja?"])
        let raw = try #require(request.url?.absoluteString)
        #expect(raw.contains("query=C%2B%2B%20%26%20%C3%96l%3D100%25%3B%20ja%3F"))
    }

    @Test("Cover- und Stream-URLs sind innerhalb einer Sitzung stabil")
    func stableMediaURLs() {
        let client = SubsonicClient(configuration: TestServer.configuration)
        #expect(client.coverArtURL(id: "al-1", size: 300) == client.coverArtURL(id: "al-1", size: 300))
        #expect(client.streamURL(songID: "1") == client.streamURL(songID: "1"))
    }

    @Test("Stream-URL: Original und umgewandelt")
    func streamURLs() throws {
        let (client, _) = TestServer.client { _ in .init(data: Data()) }

        let original = URLRequest(url: client.streamURL(songID: "abc"))
        #expect(original.url?.path() == "/rest/stream.view")
        #expect(original.parameters["id"] == ["abc"])
        #expect(original.parameters["format"] == ["raw"])
        #expect(original.parameters["maxBitRate"] == nil)

        let transcoded = URLRequest(
            url: client.streamURL(songID: "abc", format: .transcoded("mp3"), maxBitRate: 320, timeOffset: 42)
        )
        #expect(transcoded.parameters["format"] == ["mp3"])
        #expect(transcoded.parameters["maxBitRate"] == ["320"])
        #expect(transcoded.parameters["timeOffset"] == ["42"])

        let cover = URLRequest(url: client.coverArtURL(id: "al-1", size: 600))
        #expect(cover.parameters["id"] == ["al-1"])
        #expect(cover.parameters["size"] == ["600"])
    }

    @Test("Lange Titellisten gehen per POST im Rumpf, nicht in der URL")
    func formPost() async throws {
        let (client, transport) = try TestServer.client(fixture: "getPlaylist")
        let ids = (1...2000).map { "titel-\($0)" }
        try await client.createPlaylist(name: "Groß & lang", songIDs: ids)

        let request = try #require(transport.recorded.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.query() == nil)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.parameters["name"] == ["Groß & lang"])
        #expect(request.parameters["songId"] == ids)
        #expect(request.parameters["u"] == ["anna"])
    }

    @Test("Parameter der einzelnen Endpunkte")
    func endpointParameters() async throws {
        let ok = try Fixture.data("ping")
        let (client, transport) = TestServer.client { _ in .init(data: ok) }

        _ = try await client.albumList(.byYear(from: 1990, to: 1999), size: 500, offset: 1000, musicFolderID: "1")
        _ = try await client.albumList(.byGenre("Hip-Hop/Rap"))
        try await client.star(songIDs: ["s1", "s2"], albumIDs: ["a1"], artistIDs: ["k1"])
        try await client.setRating(id: "s1", rating: 9)
        try await client.scrobble(songID: "s1", at: Date(timeIntervalSince1970: 1_700_000_000), submission: false)
        try await client.updatePlaylist(id: "p1", name: "Neu", isPublic: true, addingSongIDs: ["s3"], removingIndexes: [0, 4])
        try await client.savePlayQueue(songIDs: ["s1", "s2"], currentSongID: "s2", positionMilliseconds: 61_500)

        let requests = transport.recorded
        #expect(requests.map { $0.url?.lastPathComponent } == [
            "getAlbumList2.view", "getAlbumList2.view", "star.view", "setRating.view",
            "scrobble.view", "updatePlaylist.view", "savePlayQueue.view",
        ])

        #expect(requests[0].parameters["type"] == ["byYear"])
        #expect(requests[0].parameters["fromYear"] == ["1990"])
        #expect(requests[0].parameters["toYear"] == ["1999"])
        #expect(requests[0].parameters["size"] == ["500"])
        #expect(requests[0].parameters["offset"] == ["1000"])
        #expect(requests[0].parameters["musicFolderId"] == ["1"])

        #expect(requests[1].parameters["type"] == ["byGenre"])
        #expect(requests[1].parameters["genre"] == ["Hip-Hop/Rap"])

        #expect(requests[2].parameters["id"] == ["s1", "s2"])
        #expect(requests[2].parameters["albumId"] == ["a1"])
        #expect(requests[2].parameters["artistId"] == ["k1"])

        #expect(requests[3].parameters["rating"] == ["5"], "Bewertung wird auf 0…5 begrenzt")

        #expect(requests[4].parameters["time"] == ["1700000000000"])
        #expect(requests[4].parameters["submission"] == ["false"])

        #expect(requests[5].parameters["playlistId"] == ["p1"])
        #expect(requests[5].parameters["name"] == ["Neu"])
        #expect(requests[5].parameters["public"] == ["true"])
        #expect(requests[5].parameters["comment"] == nil)
        #expect(requests[5].parameters["songIdToAdd"] == ["s3"])
        #expect(requests[5].parameters["songIndexToRemove"] == ["0", "4"])

        #expect(requests[6].parameters["id"] == ["s1", "s2"])
        #expect(requests[6].parameters["current"] == ["s2"])
        #expect(requests[6].parameters["position"] == ["61500"])
    }

    @Test("Server-Adresse aus Benutzereingabe", arguments: [
        ("musik.example.com", "https://musik.example.com"),
        ("  https://musik.example.com/  ", "https://musik.example.com"),
        ("https://musik.example.com/app/#/album", "https://musik.example.com"),
        ("https://example.com/navidrome/app/", "https://example.com/navidrome"),
        ("https://example.com/navidrome/rest", "https://example.com/navidrome"),
        ("192.168.1.20:4533", "http://192.168.1.20:4533"),
        ("localhost:4533", "http://localhost:4533"),
        ("nas.local:4533/", "http://nas.local:4533"),
        ("nas:4533", "http://nas:4533"),
        ("100.101.102.103:4533", "http://100.101.102.103:4533"),
        ("HTTP://Example.com", "http://Example.com"),
    ])
    func normalizedBaseURL(input: String, expected: String) {
        #expect(ServerConfiguration.normalizedBaseURL(from: input)?.absoluteString == expected)
    }

    @Test("Unbrauchbare Server-Adressen werden abgelehnt", arguments: ["", "   ", "ftp://example.com", "https://"])
    func invalidBaseURL(input: String) {
        #expect(ServerConfiguration.normalizedBaseURL(from: input) == nil)
    }
}
