import Foundation
import Testing
@testable import NavidromeKit

@Suite("Artist info")
struct ArtistInfoTests {
    @Test("The biography loses its Last.fm link, tags and entities")
    func plainBiography() {
        let info = ArtistInfo(
            biography: "  Jet are an Australian <b>rock</b> band &amp; &quot;loud&quot;. <a target='_blank' href=\"https://www.last.fm/music/Jet\">Read more on Last.fm</a>"
        )
        #expect(info.plainBiography == "Jet are an Australian rock band & \"loud\".")
    }

    @Test("An empty biography is no biography")
    func empty() {
        #expect(ArtistInfo(biography: " <a href=\"x\">Read more on Last.fm</a>").plainBiography == nil)
        #expect(ArtistInfo(biography: nil).plainBiography == nil)
    }
}
