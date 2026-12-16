import CoreGraphics
import Foundation
import ImageIO
import NavidromeKit
import Synchronization

// Ein Navidrome-Server im Speicher: beantwortet genau die Anfragen, die der Abgleich stellt.
// Damit lassen sich Änderungen auf dem Server (neu, geändert, gelöscht) gezielt durchspielen.

struct FakeArtist: Sendable {
    var id: String
    var name: String
    var starred: Date?
}

struct FakeAlbum: Sendable {
    var id: String
    var name: String
    var artistID: String
    var year = 2000
    var genres = ["Rock"]
    var isCompilation = false
    var starred: Date?
}

struct FakeTrack: Sendable {
    var id: String
    var title: String
    var albumID: String
    /// Abweichender Interpret (Sampler); sonst der Albuminterpret.
    var artistName: String?
    var track = 1
    var disc = 1
    var duration = 200
    var size = 5_000_000
    var suffix = "flac"
    var starred: Date?
    var rating = 0
    var playCount = 0
    /// ReplayGain-Angaben, wie Navidrome sie liefert (`trackGain`, `albumGain`, `trackPeak`, `albumPeak`).
    var replayGain: [String: Double] = [:]
}

struct FakePlaylist: Sendable {
    var id: String
    var name: String
    var trackIDs: [String]
    var changed = Date(timeIntervalSince1970: 1_790_000_000)
    var isReadOnly = false
}

struct FakeLibrary: Sendable {
    var lastScan = Date(timeIntervalSince1970: 1_800_000_000)
    var artists: [FakeArtist] = []
    var albums: [FakeAlbum] = []
    var tracks: [FakeTrack] = []
    var playlists: [FakePlaylist] = []
    /// Nummer der nächsten Liste, die über `createPlaylist` entsteht.
    var nextPlaylistNumber = 100
    /// Obergrenze, auf die der Server Seiten kürzt (Navidrome: 500).
    var maxPageSize = 500

    /// Kleine, von Hand gebaute Mediathek mit den interessanten Sonderfällen.
    static var small: FakeLibrary {
        var library = FakeLibrary()
        library.artists = [
            FakeArtist(id: "a1", name: "The Alphas"),
            FakeArtist(id: "a2", name: "Émile Zeta"),
            FakeArtist(id: "a3", name: "Various Artists"),
        ]
        library.albums = [
            FakeAlbum(id: "al1", name: "First", artistID: "a1", year: 1999),
            FakeAlbum(id: "al2", name: "Second", artistID: "a1", year: 2005, genres: ["Rock", "Indie"]),
            FakeAlbum(id: "al3", name: "Ça ira", artistID: "a2", year: 2010, genres: ["Chanson"]),
            FakeAlbum(id: "al4", name: "Sampler", artistID: "a3", year: 2015, genres: ["Pop"], isCompilation: true),
        ]
        library.tracks = [
            FakeTrack(id: "t1", title: "One", albumID: "al1", track: 1, duration: 100, size: 1000),
            FakeTrack(id: "t2", title: "Two", albumID: "al1", track: 2, duration: 110, size: 1100),
            FakeTrack(id: "t3", title: "Three", albumID: "al1", track: 3, duration: 120, size: 1200, rating: 5),
            FakeTrack(id: "t4", title: "Four", albumID: "al2", track: 1, duration: 130, size: 1300),
            FakeTrack(id: "t5", title: "Five", albumID: "al2", track: 2, duration: 140, size: 1400),
            FakeTrack(id: "t6", title: "Été", albumID: "al3", track: 1, duration: 150, size: 1500),
            FakeTrack(id: "t7", title: "Hiver", albumID: "al3", track: 2, duration: 160, size: 1600),
            FakeTrack(id: "t8", title: "Printemps", albumID: "al3", track: 3, duration: 170, size: 1700),
            FakeTrack(id: "t9", title: "Guest Spot", albumID: "al4", artistName: "The Alphas", track: 1, duration: 180, size: 1800, suffix: "mp3"),
            FakeTrack(id: "t10", title: "Solo", albumID: "al4", artistName: "Nobody", track: 2, duration: 190, size: 1900, suffix: "mp3"),
        ]
        library.playlists = [
            FakePlaylist(id: "p1", name: "Favorites", trackIDs: ["t3", "t1", "t9"]),
        ]
        return library
    }

    /// Große, gleichförmige Mediathek für Tempo-Messungen.
    static func generated(artists: Int, albumsPerArtist: Int, tracksPerAlbum: Int) -> FakeLibrary {
        var library = FakeLibrary()
        library.artists.reserveCapacity(artists)
        library.albums.reserveCapacity(artists * albumsPerArtist)
        library.tracks.reserveCapacity(artists * albumsPerArtist * tracksPerAlbum)
        let genres = ["Rock", "Pop", "Jazz", "Electronic", "Classical", "Hip-Hop", "Metal", "Folk"]
        for a in 0..<artists {
            library.artists.append(FakeArtist(id: "a\(a)", name: "Artist \(a)"))
            for b in 0..<albumsPerArtist {
                let albumID = "al\(a)-\(b)"
                library.albums.append(FakeAlbum(
                    id: albumID, name: "Album \(b) of Artist \(a)", artistID: "a\(a)",
                    year: 1970 + (a + b) % 55, genres: [genres[(a + b) % genres.count]]
                ))
                for t in 0..<tracksPerAlbum {
                    library.tracks.append(FakeTrack(
                        id: "t\(a)-\(b)-\(t)", title: "Track \(t) on Album \(b) of Artist \(a)",
                        albumID: albumID, track: t + 1, duration: 180 + t, size: 30_000_000 + t
                    ))
                }
            }
        }
        return library
    }
}

final class FakeNavidrome: HTTPTransport {
    private struct State: Sendable {
        var library: FakeLibrary
        var requests: [String] = []
        /// Endpunkt → Nummer des Aufrufs (ab 1), der mit einem Netzwerkfehler scheitert.
        var failures: [String: Int] = [:]
        var calls: [String: Int] = [:]
        var delay: Duration?
        /// Endpunkt → läuft einmal, nachdem die Antwort feststeht und bevor sie ankommt.
        var hooks: [String: @Sendable () async -> Void] = [:]
    }

    private let state: Mutex<State>

    init(_ library: FakeLibrary = .small) {
        state = Mutex(State(library: library))
    }

    // MARK: - Steuerung aus den Tests

    /// Ändert die Mediathek auf dem „Server“.
    func update(_ change: (inout FakeLibrary) -> Void) {
        state.withLock { change(&$0.library) }
    }

    /// Wie `update`, tut aber zusätzlich so, als hätte der Server danach neu gescannt.
    func rescan(_ change: (inout FakeLibrary) -> Void = { _ in }) {
        state.withLock {
            change(&$0.library)
            $0.library.lastScan += 60
        }
    }

    /// Namen der bisher aufgerufenen Endpunkte, in Reihenfolge.
    var requests: [String] { state.withLock { $0.requests } }

    func count(of endpoint: String) -> Int {
        state.withLock { $0.requests.count { $0 == endpoint } }
    }

    func resetLog() {
        state.withLock {
            $0.requests = []
            $0.calls = [:]
        }
    }

    /// Der `call`-te Aufruf von `endpoint` (gezählt ab dem letzten `resetLog`) scheitert.
    func fail(_ endpoint: String, onCall call: Int) {
        state.withLock { $0.failures[endpoint] = call }
    }

    func setDelay(_ delay: Duration?) {
        state.withLock { $0.delay = delay }
    }

    /// Führt `action` einmal aus, während die nächste Antwort auf `endpoint` unterwegs ist.
    func whileAnswering(_ endpoint: String, _ action: @escaping @Sendable () async -> Void) {
        state.withLock { $0.hooks[endpoint] = action }
    }

    // MARK: - HTTPTransport

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(filePath: "/")
        let endpoint = url.deletingPathExtension().lastPathComponent

        // POST-Anfragen tragen ihre Parameter im Rumpf.
        var items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let body = request.httpBody.flatMap({ String(data: $0, encoding: .utf8) }) {
            var form = URLComponents()
            form.percentEncodedQuery = body.replacingOccurrences(of: "+", with: "%20")
            items += form.queryItems ?? []
        }
        let parameters = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        // Mehrfach vorkommende Parameter (`id` bei star/unstar) gehen im Wörterbuch verloren.
        let ids = items.filter { $0.name == "id" }.compactMap(\.value)
        let lists = Dictionary(grouping: items, by: \.name).mapValues { $0.compactMap(\.value) }

        let (result, delay, hook) = state.withLock { state -> (Result<(Data, String), URLError>, Duration?, (@Sendable () async -> Void)?) in
            state.requests.append(endpoint)
            state.calls[endpoint, default: 0] += 1
            if state.failures[endpoint] == state.calls[endpoint] {
                state.failures[endpoint] = nil
                return (.failure(URLError(.networkConnectionLost)), state.delay, nil)
            }
            if endpoint == "getCoverArt" {
                return (.success((Self.coverData, "image/png")), state.delay, nil)
            }
            Self.applyChange(endpoint, ids: ids, parameters, to: &state.library)
            var parameters = parameters
            if let id = Self.applyPlaylistChange(endpoint, parameters, lists, to: &state.library) { parameters["id"] = id }
            let hook = state.hooks.removeValue(forKey: endpoint)
            let payload = Self.respond(to: endpoint, parameters, library: state.library)
            var body: [String: Any] = [
                "status": "ok", "version": "1.16.1", "type": "navidrome",
                "serverVersion": "0.65.0 (fake)", "openSubsonic": true,
            ]
            for (key, value) in payload { body[key] = value }
            let data = (try? JSONSerialization.data(withJSONObject: ["subsonic-response": body])) ?? Data()
            return (.success((data, "application/json")), state.delay, hook)
        }

        await hook?()

        if let delay {
            try await Task.sleep(for: delay)
        }
        let (data, contentType) = try result.get()
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": contentType]
        )!
        return (data, response)
    }

    // MARK: - Änderungen durch den Client

    private static func applyChange(_ endpoint: String, ids: [String], _ parameters: [String: String], to library: inout FakeLibrary) {
        guard ["star", "unstar", "setRating"].contains(endpoint) else { return }
        for index in library.tracks.indices where ids.contains(library.tracks[index].id) {
            switch endpoint {
            case "star": library.tracks[index].starred = library.tracks[index].starred ?? Date(timeIntervalSince1970: 1_795_000_000)
            case "unstar": library.tracks[index].starred = nil
            default: library.tracks[index].rating = Int(parameters["rating"] ?? "") ?? 0
            }
        }
    }

    /// Anlegen, Ändern und Löschen von Wiedergabelisten. Liefert die ID der Liste, die `createPlaylist` zurückgibt.
    private static func applyPlaylistChange(
        _ endpoint: String, _ parameters: [String: String], _ lists: [String: [String]], to library: inout FakeLibrary
    ) -> String? {
        switch endpoint {
        case "createPlaylist":
            let songs = lists["songId"] ?? []
            if let id = parameters["playlistId"], let index = library.playlists.firstIndex(where: { $0.id == id }) {
                library.playlists[index].trackIDs = songs
                library.playlists[index].changed += 1
                return id
            }
            let id = "p\(library.nextPlaylistNumber)"
            library.nextPlaylistNumber += 1
            library.playlists.append(FakePlaylist(id: id, name: parameters["name"] ?? "", trackIDs: songs))
            return id
        case "updatePlaylist":
            guard let index = library.playlists.firstIndex(where: { $0.id == parameters["playlistId"] }) else { return nil }
            if let name = parameters["name"] { library.playlists[index].name = name }
            // Wie Navidrome: erst entfernen (Stellen der alten Liste), dann anhängen.
            for position in (lists["songIndexToRemove"] ?? []).compactMap(Int.init).sorted(by: >)
            where position < library.playlists[index].trackIDs.count {
                library.playlists[index].trackIDs.remove(at: position)
            }
            library.playlists[index].trackIDs += lists["songIdToAdd"] ?? []
            library.playlists[index].changed += 1
            return nil
        case "deletePlaylist":
            library.playlists.removeAll { $0.id == parameters["id"] }
            return nil
        default:
            return nil
        }
    }

    // MARK: - Antworten

    private static func respond(to endpoint: String, _ parameters: [String: String], library: FakeLibrary) -> [String: Any] {
        func page<Element>(_ all: [Element], size: String, offset: String) -> ArraySlice<Element> {
            let start = min(Int(parameters[offset] ?? "") ?? 0, all.count)
            let count = min(Int(parameters[size] ?? "") ?? 20, library.maxPageSize)
            return all[start..<min(start + count, all.count)]
        }

        switch endpoint {
        case "ping":
            return [:]

        case "getScanStatus":
            return ["scanStatus": [
                "scanning": false, "count": library.tracks.count, "lastScan": iso(library.lastScan),
            ]]

        case "getArtists":
            let albumCounts = Dictionary(library.albums.map { ($0.artistID, 1) }, uniquingKeysWith: +)
            let artists = library.artists.map { artistJSON($0, albumCount: albumCounts[$0.id] ?? 0) }
            return ["artists": ["ignoredArticles": "The El La", "index": [["name": "#", "artist": artists]]]]

        case "getGenres":
            let albums = Dictionary(library.albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var songCounts: [String: Int] = [:]
            for track in library.tracks {
                for genre in albums[track.albumID]?.genres ?? [] { songCounts[genre, default: 0] += 1 }
            }
            var albumCounts: [String: Int] = [:]
            for album in library.albums {
                for genre in album.genres { albumCounts[genre, default: 0] += 1 }
            }
            let genres = albumCounts.keys.sorted().map {
                ["value": $0, "songCount": songCounts[$0] ?? 0, "albumCount": albumCounts[$0] ?? 0] as [String: Any]
            }
            return ["genres": ["genre": genres]]

        case "getAlbumList2":
            let lookup = Lookup(library)
            let albums = page(library.albums, size: "size", offset: "offset").map { lookup.albumJSON($0) }
            return ["albumList2": albums.isEmpty ? [:] : ["album": albums]]

        case "search3":
            let lookup = Lookup(library)
            let songs = page(library.tracks, size: "songCount", offset: "songOffset").map { lookup.songJSON($0) }
            return ["searchResult3": songs.isEmpty ? [:] : ["song": songs]]

        case "getStarred2":
            let lookup = Lookup(library)
            let albumCounts = Dictionary(library.albums.map { ($0.artistID, 1) }, uniquingKeysWith: +)
            return ["starred2": [
                "artist": library.artists.filter { $0.starred != nil }.map { artistJSON($0, albumCount: albumCounts[$0.id] ?? 0) },
                "album": library.albums.filter { $0.starred != nil }.map { lookup.albumJSON($0) },
                "song": library.tracks.filter { $0.starred != nil }.map { lookup.songJSON($0) },
            ]]

        case "getPlaylists":
            let lookup = Lookup(library)
            let playlists = library.playlists.map { lookup.playlistJSON($0, withEntries: false) }
            return ["playlists": playlists.isEmpty ? [:] : ["playlist": playlists]]

        case "getPlaylist", "createPlaylist":
            guard let playlist = library.playlists.first(where: { $0.id == parameters["id"] }) else { return [:] }
            return ["playlist": Lookup(library).playlistJSON(playlist, withEntries: true)]

        default:
            return [:]
        }
    }

    private struct Lookup {
        let artists: [String: FakeArtist]
        let albums: [String: FakeAlbum]
        let tracks: [String: FakeTrack]
        let tracksPerAlbum: [String: (count: Int, duration: Int)]

        init(_ library: FakeLibrary) {
            artists = Dictionary(library.artists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            albums = Dictionary(library.albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            tracks = Dictionary(library.tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var perAlbum: [String: (count: Int, duration: Int)] = [:]
            for track in library.tracks {
                let current = perAlbum[track.albumID] ?? (0, 0)
                perAlbum[track.albumID] = (current.count + 1, current.duration + track.duration)
            }
            tracksPerAlbum = perAlbum
        }

        func albumJSON(_ album: FakeAlbum) -> [String: Any] {
            let artist = artists[album.artistID]?.name ?? ""
            var json: [String: Any] = [
                "id": album.id, "name": album.name, "artist": artist, "artistId": album.artistID,
                "displayArtist": artist, "coverArt": "al-\(album.id)_0001",
                "songCount": tracksPerAlbum[album.id]?.count ?? 0,
                "duration": tracksPerAlbum[album.id]?.duration ?? 0,
                "year": album.year, "genre": album.genres.first ?? "",
                "genres": album.genres.map { ["name": $0] },
                "isCompilation": album.isCompilation,
                "created": "2026-01-01T00:00:00Z", "sortName": album.name.lowercased(),
                "userRating": 0, "musicBrainzId": "",
            ]
            if let starred = album.starred { json["starred"] = iso(starred) }
            return json
        }

        func songJSON(_ track: FakeTrack) -> [String: Any] {
            let album = albums[track.albumID]
            let albumArtist = album.flatMap { artists[$0.artistID] }
            let artistName = track.artistName ?? albumArtist?.name ?? ""
            var json: [String: Any] = [
                "id": track.id, "title": track.title, "album": album?.name ?? "", "albumId": track.albumID,
                "artist": artistName, "displayArtist": artistName,
                "displayAlbumArtist": albumArtist?.name ?? "",
                "albumArtists": albumArtist.map { [["id": $0.id, "name": $0.name]] } ?? [],
                "track": track.track, "discNumber": track.disc, "year": album?.year ?? 0,
                "genres": (album?.genres ?? []).map { ["name": $0] },
                "coverArt": "dc-\(track.albumID):\(track.disc)",
                "duration": track.duration, "size": track.size, "suffix": track.suffix,
                "contentType": track.suffix == "mp3" ? "audio/mpeg" : "audio/flac",
                "bitRate": 900, "bitDepth": 16, "samplingRate": 44100, "channelCount": 2,
                "path": "\(artistName)/\(album?.name ?? "")/\(track.title).\(track.suffix)",
                "playCount": track.playCount, "created": "2026-01-01T00:00:00Z",
                "bpm": 0, "comment": "", "replayGain": track.replayGain,
            ]
            // Nur wenn der Titel vom Albuminterpreten stammt, kennt der Server dessen ID.
            if track.artistName == nil, let albumArtist { json["artistId"] = albumArtist.id }
            if track.rating > 0 { json["userRating"] = track.rating }
            if let starred = track.starred { json["starred"] = iso(starred) }
            return json
        }

        func playlistJSON(_ playlist: FakePlaylist, withEntries: Bool) -> [String: Any] {
            let entries = playlist.trackIDs.compactMap { tracks[$0] }
            var json: [String: Any] = [
                "id": playlist.id, "name": playlist.name, "owner": "admin", "public": false,
                "readonly": playlist.isReadOnly, "songCount": entries.count,
                "duration": entries.reduce(0) { $0 + $1.duration },
                "created": "2026-01-01T00:00:00Z", "changed": iso(playlist.changed),
                "coverArt": "pl-\(playlist.id)",
            ]
            if withEntries { json["entry"] = entries.map(songJSON) }
            return json
        }
    }

    private static func artistJSON(_ artist: FakeArtist, albumCount: Int) -> [String: Any] {
        var json: [String: Any] = [
            "id": artist.id, "name": artist.name, "albumCount": albumCount,
            "coverArt": "ar-\(artist.id)", "roles": ["albumartist", "artist"], "musicBrainzId": "",
        ]
        if let starred = artist.starred { json["starred"] = iso(starred) }
        return json
    }

    private static func iso(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt))
    }

    /// Ein echtes, winziges PNG, damit auch das Dekodieren geprüft werden kann.
    static let coverData: Data = {
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }()
}
