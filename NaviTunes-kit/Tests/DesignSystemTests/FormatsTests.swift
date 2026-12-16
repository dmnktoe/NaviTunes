import Testing
@testable import DesignSystem

@Suite("Formats")
struct FormatsTests {
    @Test("Song time: minutes and seconds, with hours from one hour on")
    func trackTime() {
        #expect(Formats.trackTime(seconds: 0) == "0:00")
        #expect(Formats.trackTime(seconds: 7) == "0:07")
        #expect(Formats.trackTime(seconds: 187) == "3:07")
        #expect(Formats.trackTime(seconds: 3599) == "59:59")
        #expect(Formats.trackTime(seconds: 3765) == "1:02:45")
    }

    @Test("Negative duration counts as zero")
    func negativeTrackTime() {
        #expect(Formats.trackTime(seconds: -12) == "0:00")
    }

    @Test("Count with singular and plural")
    func count() {
        #expect(Formats.count(1, one: "album", many: "albums") == "1 album")
        #expect(Formats.count(0, one: "album", many: "albums") == "0 albums")
        #expect(Formats.count(12, one: "album", many: "albums") == "12 albums")
    }

    @Test("Song count in the status line: singular and plural")
    func songCount() {
        #expect(Formats.songCount(1) == "1 song")
        #expect(Formats.songCount(0) == "0 songs")
        #expect(Formats.songCount(30) == "30 songs")
        #expect(Formats.summary(tracks: 1, seconds: 0, bytes: 0).hasPrefix("1 song, "))
    }
}

