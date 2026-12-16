import Foundation

/// Trennt Einstellungen und Schlüsselbund-Einträge der Entwicklung von den echten.
///
/// Debug-Builds, die mit `NAVITUNES_PROFILE=dev` gestartet werden, benutzen eigene Einstellungen und
/// einen eigenen Schlüsselbund-Namen. So berührt ein Testlauf gegen den Testserver nie das Konto,
/// das im normalen Betrieb eingerichtet ist.
enum AppProfile {
    static let bundleID = "local.navitunes.NaviTunes"

    static let name: String? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_PROFILE"].flatMap { $0.isEmpty ? nil : $0 }
        #else
        nil
        #endif
    }()

    static let defaults: UserDefaults = name.flatMap { UserDefaults(suiteName: "\(bundleID).\($0)") } ?? .standard

    static let keychainService = name.map { "\(bundleID).\($0)" } ?? bundleID

    /// Zugangsdaten zum Vorbelegen der Server-Einrichtung (nur Debug-Builds, aus `DevServer/dev.env`).
    static let prefill: (address: String, username: String, password: String)? = {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let address = environment["NAVIDROME_TEST_URL"],
           let username = environment["NAVIDROME_TEST_USER"],
           let password = environment["NAVIDROME_TEST_PASSWORD"] {
            return (address, username, password)
        }
        #endif
        return nil
    }()

    /// Dateiendungen, die die App zum Testen für abspielbar hält, obwohl macOS sie nicht lesen kann (nur
    /// Debug-Builds, etwa `NAVITUNES_ASSUME_PLAYABLE=wv`). Damit lässt sich prüfen, dass die Wiedergabe
    /// nach dem gescheiterten Versuch auf die Umwandlung durch den Server ausweicht.
    static let assumedPlayable: Set<String> = {
        #if DEBUG
        let list = ProcessInfo.processInfo.environment["NAVITUNES_ASSUME_PLAYABLE"] ?? ""
        return Set(list.lowercased().split(separator: ",").map(String.init))
        #else
        []
        #endif
    }()

    /// Schreibt jede Sekunde Stelle und Pegel der Wiedergabe ins Protokoll (nur Debug-Builds,
    /// `NAVITUNES_AUDIO_LOG=1`). Damit lässt sich auch stumm prüfen, dass wirklich Ton fließt.
    static let logsAudio: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_AUDIO_LOG"] == "1"
        #else
        false
        #endif
    }()

    /// Zeigt statt der echten Mediathek so viele erzeugte Titel (nur Debug-Builds, `NAVITUNES_DEMO_TRACKS=50000`).
    /// Damit lässt sich prüfen, wie flüssig die Ansichten bei großen Mediatheken bleiben.
    static let demoTrackCount: Int? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_DEMO_TRACKS"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        #else
        nil
        #endif
    }()
}

/// Schlüssel der Einstellungen.
enum SettingsKey {
    static let account = "account"
    /// Beim Wechsel zurück zur App nach Änderungen sehen.
    static let syncOnActivate = "syncOnActivate"
    /// Obergrenze des Cover-Caches in MB, `0` bedeutet unbegrenzt.
    static let coverCacheLimit = "coverCacheLimitMB"

    static let defaultCoverCacheLimit = 1000
    /// Nach jedem Abgleich die Cover aller Alben laden, statt erst beim Anzeigen.
    static let prefetchCovers = "prefetchAlbumCovers"

    /// Ansicht von „Musik“: `MusicViewMode.rawValue`.
    static let musicViewMode = "musicViewMode"
    /// Spaltenbrowser über der Titelliste eingeblendet.
    static let showColumnBrowser = "showColumnBrowser"
    /// Höhe des Spaltenbrowsers in Punkt.
    static let columnBrowserHeight = "columnBrowserHeight"
    /// Sortierung der Titelliste: Spalte (`TrackSortField.rawValue`) und Richtung.
    static let trackSortField = "trackSortField"
    static let trackSortAscending = "trackSortAscending"
    /// Sortierung je Wiedergabeliste: ID → Spalte, mit „-“ davor absteigend. Ohne Eintrag gilt die Reihenfolge der Liste.
    static let playlistSort = "playlistSort"
    /// Darstellungsoptionen der Titellisten: `RowDensity.rawValue`, `RowTextSize.rawValue`, Streifen, Trennlinien.
    static let trackRowDensity = "trackRowDensity"
    static let trackTextSize = "trackTextSize"
    static let trackRowStripes = "trackRowStripes"
    static let trackRowLines = "trackRowLines"
    /// Kantenlänge der Cover in Punkt: im Albumraster und in der Albumliste.
    static let albumGridCoverSize = "albumGridCoverSize"
    static let albumListCoverSize = "albumListCoverSize"

    /// Lautstärke von 0 bis 1 (Stellung des Reglers).
    static let volume = "volume"
    /// Auf iOS regelt das System die Lautstärke; der eigene Regler der App steht dort voll auf.
    #if os(iOS)
    static let defaultVolume = 1.0
    #else
    static let defaultVolume = 0.8
    #endif
    static let shuffle = "shuffle"
    /// `PlayQueue.RepeatMode.rawValue`.
    static let repeatMode = "repeatMode"
    /// Das LCD zeigt rechts die Restzeit statt der Gesamtdauer.
    static let lcdShowsRemaining = "lcdShowsRemaining"

    /// Titel überblenden, und wie viele Sekunden lang (1 bis 12).
    static let crossfade = "crossfade"
    static let crossfadeSeconds = "crossfadeSeconds"
    static let defaultCrossfadeSeconds = 6.0
    /// Lautstärkeanpassung: `VolumeAdjustment.Mode.rawValue`.
    static let volumeAdjustment = "volumeAdjustment"
    /// Der Equalizer als JSON (`Equalizer`).
    static let equalizer = "equalizer"

    /// Cover Flow: Höhe der Bühne und das Album, das zuletzt in der Mitte stand.
    static let coverFlowHeight = "coverFlowHeight"
    static let coverFlowAlbum = "coverFlowAlbum"

    /// Zuletzt gewählter Eintrag der Seitenleiste (`SidebarItem.storageKey`).
    static let sidebarSelection = "sidebarSelection"
    /// Der Mini-Player war beim Beenden offen und kommt beim nächsten Start wieder.
    static let miniPlayerOpen = "miniPlayerOpen"
    /// Der Mini-Player bleibt über allen anderen Fenstern.
    static let miniPlayerFloats = "miniPlayerFloats"
}
