import Foundation
import LibraryStore
import NavidromeKit
import Testing
@testable import yl33lyMusicCore

@Suite("Release info")
struct ReleaseInfoTests {
    private func release(_ json: String) throws -> Album {
        try JSONDecoder().decode(Album.self, from: Data(json.utf8))
    }

    @Test("A compilation with label and full release date")
    func compilation() throws {
        let album = try release("""
            {"id": "al1", "name": "GTA VI The Album", "isCompilation": true, "releaseTypes": ["Compilation"],
             "recordLabels": [{"name": "Atlantic Records"}], "releaseDate": {"year": 2026, "month": 11, "day": 20}}
            """)
        let info = ReleaseInfo(release: album, album: nil)
        #expect(info.kind == .compilation)
        #expect(info.year == 2026)
        #expect(info.copyright == "℗ 2026 Atlantic Records")
        #expect(info.date?.contains("2026") == true)
        #expect(info.date != "2026")
    }

    @Test("The library's compilation flag counts before the server answers")
    func localCompilation() {
        var row = AlbumRow(id: "al1", name: "Sampler", artist: "Various Artists", artistID: "va", year: 2015)
        row.isCompilation = true
        let info = ReleaseInfo(release: nil, album: row)
        #expect(info.kind == .compilation)
        #expect(info.year == 2015)
        #expect(info.date == nil)
        #expect(info.copyright == nil)
    }

    @Test("Release types decide single, EP and live; a year alone stays a year")
    func kinds() throws {
        let single = try release(#"{"id": "s", "releaseTypes": ["Single"], "releaseDate": {"year": 2001}}"#)
        #expect(ReleaseInfo(release: single, album: nil).kind == .single)
        #expect(ReleaseInfo(release: single, album: nil).date == "2001")
        let ep = try release(#"{"id": "e", "releaseTypes": ["ep"], "recordLabels": [{"name": "Sub Pop"}, {"name": ""}]}"#)
        #expect(ReleaseInfo(release: ep, album: nil).kind == .ep)
        #expect(ReleaseInfo(release: ep, album: nil).copyright == "℗ Sub Pop")
        let live = try release(#"{"id": "l", "releaseTypes": ["album", "live"]}"#)
        #expect(ReleaseInfo(release: live, album: nil).kind == .live)
        #expect(ReleaseInfo(release: nil, album: nil).kind == .album)
    }
}
