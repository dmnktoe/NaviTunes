import Foundation
import LibraryStore
import Testing
@testable import yl33lyMusicCore

@Suite("MusicBrainz release matching")
struct MusicBrainzReleaseTests {
    @Test("Missing titles retain their disc and track positions")
    func multiDisc() {
        let discOne = releaseTrack("Déjà  vu", disc: 1, position: 1)
        let middle = releaseTrack("Interlude", disc: 1, position: 2)
        let discTwo = releaseTrack("Reprise", disc: 2, position: 1)
        let end = releaseTrack("Finale", disc: 2, position: 2)
        #expect(ReleaseTrackMatch.compare([
            local("déjà vu", disc: 1, number: 1), local("Reprise", disc: 2, number: 1)
        ], with: [end, discTwo, middle, discOne]) == .matched(missing: [middle, end], placements: [:]))
    }

    @Test("The complete edition is distinct from an ambiguous edition")
    func completeAndMismatched() {
        let first = releaseTrack("Intro", position: 1)
        #expect(ReleaseTrackMatch.compare([local("Intro", number: 1)], with: [first])
            == .matched(missing: [], placements: [:]))
        #expect(ReleaseTrackMatch.compare([local("Alternate Intro", number: 1)], with: [first]) == .ambiguous)
        #expect(ReleaseTrackMatch.compare([local("Intro", number: 1)], with: [first, first]) == .ambiguous)
    }

    @Test("An unnumbered title is placed only when its match is unique")
    func unnumbered() {
        let first = releaseTrack("Intro", position: 1)
        let second = releaseTrack("Finale", position: 2)
        let track = local("Finale", number: 0)
        #expect(ReleaseTrackMatch.compare([track], with: [first, second])
            == .matched(missing: [first], placements: [track.id: second]))
        #expect(ReleaseTrackMatch.compare([track], with: [second, releaseTrack("Finale", position: 3)]) == .ambiguous)
    }

    @Test("The release payload supplies display durations when MusicBrainz has them")
    func decodeRelease() throws {
        let data = Data("""
        {"media":[{"position":1,"tracks":[
            {"position":1,"number":"A1","title":"Intro","length":125432},
            {"position":2,"number":"A2","title":"Reprise","length":null}
        ]}]}
        """.utf8)
        let tracks = try ReleaseTrack.decodeRelease(data)
        #expect(tracks.map(\.id) == ["1:1", "1:2"])
        #expect(tracks.map(\.number) == ["A1", "A2"])
        #expect(tracks.map(\.duration) == [125, nil])
        #expect(throws: URLError.self) {
            try ReleaseTrack.decodeRelease(Data("{\"media\":[]}".utf8))
        }
    }

    private func local(_ title: String, disc: Int = 1, number: Int) -> TrackRow {
        TrackRow(
            id: "\(disc):\(number):\(title)", title: title, artist: "Artist",
            album: "Album", albumID: "album", albumArtist: "Artist", albumArtistID: nil,
            trackNumber: number, discNumber: disc
        )
    }

    private func releaseTrack(_ title: String, disc: Int = 1, position: Int) -> ReleaseTrack {
        ReleaseTrack(disc: disc, position: position, number: String(position), title: title, duration: nil)
    }
}
