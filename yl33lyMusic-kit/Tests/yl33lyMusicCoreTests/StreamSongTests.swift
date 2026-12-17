@testable import yl33lyMusicCore
import Testing

@Suite("Stream song")
struct StreamSongTests {
    @Test("Splits artist and title around a dash")
    func splits() {
        #expect(StreamSong("Talking Heads - This Must Be the Place") == StreamSong(artist: "Talking Heads", title: "This Must Be the Place"))
        #expect(StreamSong("Nina Simone – Feeling Good") == StreamSong(artist: "Nina Simone", title: "Feeling Good"))
    }

    @Test("Leaves titles that do not split cleanly whole")
    func keepsWhole() {
        #expect(StreamSong("Morning Show") == nil)
        #expect(StreamSong("A - B - C") == nil)
        #expect(StreamSong(" - Untitled") == nil)
    }
}
