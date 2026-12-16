import Foundation

/// Keeps development settings and keychain entries apart from the real ones.
///
/// Debug builds launched with `NAVITUNES_PROFILE=dev` use their own settings and their own keychain
/// service name. That way a test run against the test server never touches the account that is set
/// up for normal use.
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

    /// Credentials that prefill the server setup (debug builds only, from `DevServer/dev.env`).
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

    /// File extensions the app treats as playable for testing even though macOS can't read them (debug
    /// builds only, e.g. `NAVITUNES_ASSUME_PLAYABLE=wv`). This checks that playback falls back to
    /// server-side transcoding after the failed attempt.
    static let assumedPlayable: Set<String> = {
        #if DEBUG
        let list = ProcessInfo.processInfo.environment["NAVITUNES_ASSUME_PLAYABLE"] ?? ""
        return Set(list.lowercased().split(separator: ",").map(String.init))
        #else
        []
        #endif
    }()

    /// Logs the playback position and level every second (debug builds only, `NAVITUNES_AUDIO_LOG=1`).
    /// This checks that audio is really flowing, even with the sound muted.
    static let logsAudio: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_AUDIO_LOG"] == "1"
        #else
        false
        #endif
    }()

    /// Shows this many generated tracks instead of the real library (debug builds only, `NAVITUNES_DEMO_TRACKS=50000`).
    /// This checks how smoothly the views perform with large libraries.
    static let demoTrackCount: Int? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_DEMO_TRACKS"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        #else
        nil
        #endif
    }()
}

/// Settings keys.
enum SettingsKey {
    static let account = "account"
    /// Check for changes when switching back to the app.
    static let syncOnActivate = "syncOnActivate"
    /// Cover cache limit in MB; `0` means unlimited.
    static let coverCacheLimit = "coverCacheLimitMB"

    static let defaultCoverCacheLimit = 1000
    /// Download the covers of all albums after every sync instead of when they are first shown.
    static let prefetchCovers = "prefetchAlbumCovers"

    /// View mode of “Music”: `MusicViewMode.rawValue`.
    static let musicViewMode = "musicViewMode"
    /// Column browser shown above the track list.
    static let showColumnBrowser = "showColumnBrowser"
    /// Height of the column browser in points.
    static let columnBrowserHeight = "columnBrowserHeight"
    /// Sort order of the track list: column (`TrackSortField.rawValue`) and direction.
    static let trackSortField = "trackSortField"
    static let trackSortAscending = "trackSortAscending"
    /// Sort order per playlist: ID → column, descending with a leading “-”. Without an entry the playlist's own order applies.
    static let playlistSort = "playlistSort"
    /// Display options of the track lists: `RowDensity.rawValue`, `RowTextSize.rawValue`, stripes, separator lines.
    static let trackRowDensity = "trackRowDensity"
    static let trackTextSize = "trackTextSize"
    static let trackRowStripes = "trackRowStripes"
    static let trackRowLines = "trackRowLines"
    /// Cover edge length in points: in the album grid and in the album list.
    static let albumGridCoverSize = "albumGridCoverSize"
    static let albumListCoverSize = "albumListCoverSize"

    /// Volume from 0 to 1 (slider position).
    static let volume = "volume"
    /// On iOS the system controls the volume; the app's own slider stays at full volume there.
    #if os(iOS)
    static let defaultVolume = 1.0
    #else
    static let defaultVolume = 0.8
    #endif
    static let shuffle = "shuffle"
    /// `PlayQueue.RepeatMode.rawValue`.
    static let repeatMode = "repeatMode"
    /// The LCD shows the remaining time on the right instead of the total duration.
    static let lcdShowsRemaining = "lcdShowsRemaining"

    /// Crossfade between tracks, and for how many seconds (1 to 12).
    static let crossfade = "crossfade"
    static let crossfadeSeconds = "crossfadeSeconds"
    static let defaultCrossfadeSeconds = 6.0
    /// Volume adjustment: `VolumeAdjustment.Mode.rawValue`.
    static let volumeAdjustment = "volumeAdjustment"
    /// The equalizer as JSON (`Equalizer`).
    static let equalizer = "equalizer"

    /// Cover Flow: height of the stage and the album that was last in the center.
    static let coverFlowHeight = "coverFlowHeight"
    static let coverFlowAlbum = "coverFlowAlbum"

    /// Last selected sidebar item (`SidebarItem.storageKey`).
    static let sidebarSelection = "sidebarSelection"
    /// The mini player was open at quit and comes back at the next launch.
    static let miniPlayerOpen = "miniPlayerOpen"
    /// The mini player stays above all other windows.
    static let miniPlayerFloats = "miniPlayerFloats"
}
