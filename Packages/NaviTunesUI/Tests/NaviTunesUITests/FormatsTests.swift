import Testing
@testable import NaviTunesUI

@Suite("Formate")
struct FormatsTests {
    @Test("Titeldauer: Minuten und Sekunden, ab einer Stunde mit Stunden")
    func trackTime() {
        #expect(Formats.trackTime(seconds: 0) == "0:00")
        #expect(Formats.trackTime(seconds: 7) == "0:07")
        #expect(Formats.trackTime(seconds: 187) == "3:07")
        #expect(Formats.trackTime(seconds: 3599) == "59:59")
        #expect(Formats.trackTime(seconds: 3765) == "1:02:45")
    }

    @Test("Negative Dauer zählt als null")
    func negativeTrackTime() {
        #expect(Formats.trackTime(seconds: -12) == "0:00")
    }

    @Test("Anzahl mit Einzahl und Mehrzahl")
    func count() {
        #expect(Formats.count(1, one: "Album", many: "Alben") == "1 Album")
        #expect(Formats.count(0, one: "Album", many: "Alben") == "0 Alben")
        #expect(Formats.count(12, one: "Album", many: "Alben") == "12 Alben")
    }
}
