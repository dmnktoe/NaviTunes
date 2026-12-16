import Foundation

/// Keeps development settings and keychain entries apart from the real ones.
///
/// Debug builds launched with `NAVITUNES_PROFILE=dev` use their own settings and their own keychain
/// service name. That way a test run against the test server never touches the account that is set
/// up for normal use.
public enum AppProfile {
    public static let bundleID = "local.navitunes.NaviTunes"

    public static let name: String? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_PROFILE"].flatMap { $0.isEmpty ? nil : $0 }
        #else
        nil
        #endif
    }()

    public static let defaults: UserDefaults = name.flatMap { UserDefaults(suiteName: "\(bundleID).\($0)") } ?? .standard

    public static let keychainService = name.map { "\(bundleID).\($0)" } ?? bundleID

    /// Credentials that prefill the server setup (debug builds only, from the environment variables `NAVIDROME_TEST_URL`, `NAVIDROME_TEST_USER` and `NAVIDROME_TEST_PASSWORD`, set in the Xcode scheme).
    public static let prefill: (address: String, username: String, password: String)? = {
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
    public static let assumedPlayable: Set<String> = {
        #if DEBUG
        let list = ProcessInfo.processInfo.environment["NAVITUNES_ASSUME_PLAYABLE"] ?? ""
        return Set(list.lowercased().split(separator: ",").map(String.init))
        #else
        []
        #endif
    }()

    /// Logs the playback position and level every second (debug builds only, `NAVITUNES_AUDIO_LOG=1`).
    /// This checks that audio is really flowing, even with the sound muted.
    public static let logsAudio: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_AUDIO_LOG"] == "1"
        #else
        false
        #endif
    }()

    /// Shows this many generated tracks instead of the real library (debug builds only, `NAVITUNES_DEMO_TRACKS=50000`).
    /// This checks how smoothly the views perform with large libraries.
    public static let demoTrackCount: Int? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["NAVITUNES_DEMO_TRACKS"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        #else
        nil
        #endif
    }()
}

/// Settings keys.
public enum SettingsKey {
    public static let account = "account"
    /// All known servers (`[Account]` as JSON) and the open one (`Account` as JSON). `account` keeps
    /// mirroring the open one for older versions.
    public static let accounts = "accounts"
    public static let activeAccount = "activeAccount"
    /// Check for changes when switching back to the app.
    public static let syncOnActivate = "syncOnActivate"
    /// Cover cache limit in MB; `0` means unlimited.
    public static let coverCacheLimit = "coverCacheLimitMB"

    public static let defaultCoverCacheLimit = 1000
    /// Download the covers of all albums after every sync instead of when they are first shown.
    public static let prefetchCovers = "prefetchAlbumCovers"

    /// View mode of “Music”: `MusicViewMode.rawValue`.
    public static let musicViewMode = "musicViewMode"
    /// Column browser shown above the track list.
    public static let showColumnBrowser = "showColumnBrowser"
    /// Height of the column browser in points.
    public static let columnBrowserHeight = "columnBrowserHeight"
    /// Sort order of the track list: column (`TrackSortField.rawValue`) and direction.
    public static let trackSortField = "trackSortField"
    public static let trackSortAscending = "trackSortAscending"
    /// Sort order per playlist: ID → column, descending with a leading “-”. Without an entry the playlist's own order applies.
    public static let playlistSort = "playlistSort"
    /// Display options of the track lists: `RowDensity.rawValue`, `RowTextSize.rawValue`, stripes, separator lines.
    public static let trackRowDensity = "trackRowDensity"
    public static let trackTextSize = "trackTextSize"
    public static let trackRowStripes = "trackRowStripes"
    public static let trackRowLines = "trackRowLines"
    /// Cover edge length in points: in the album grid and in the album list.
    public static let albumGridCoverSize = "albumGridCoverSize"
    public static let albumListCoverSize = "albumListCoverSize"

    /// Volume from 0 to 1 (slider position).
    public static let volume = "volume"
    /// On iOS the system controls the volume; the app's own slider stays at full volume there.
    #if os(iOS)
    public static let defaultVolume = 1.0
    #else
    public static let defaultVolume = 0.8
    #endif
    public static let shuffle = "shuffle"
    /// `PlayQueue.RepeatMode.rawValue`.
    public static let repeatMode = "repeatMode"
    /// The LCD shows the remaining time on the right instead of the total duration.
    public static let lcdShowsRemaining = "lcdShowsRemaining"

    /// Crossfade between tracks, and for how many seconds (1 to 12).
    public static let crossfade = "crossfade"
    public static let crossfadeSeconds = "crossfadeSeconds"
    public static let defaultCrossfadeSeconds = 6.0
    /// Volume adjustment: `VolumeAdjustment.Mode.rawValue`.
    public static let volumeAdjustment = "volumeAdjustment"
    /// The equalizer as JSON (`Equalizer`).
    public static let equalizer = "equalizer"
    /// Streaming quality (`StreamingQuality.rawValue`, kbit/s, `0` for the original): on the Mac, and on Wi-Fi on iOS.
    public static let streamingQuality = "streamingQuality"
    /// Streaming quality on cellular (iOS).
    public static let streamingQualityCellular = "streamingQualityCellular"

    /// Cover Flow: height of the stage and the album that was last in the center.
    public static let coverFlowHeight = "coverFlowHeight"
    public static let coverFlowAlbum = "coverFlowAlbum"

    /// Last selected sidebar item (`SidebarItem.storageKey`). Stored per server as `sidebarSelection.<server ID>`;
    /// the key on its own is what versions before several servers wrote.
    public static let sidebarSelection = "sidebarSelection"
    /// The mini player was open at quit and comes back at the next launch.
    public static let miniPlayerOpen = "miniPlayerOpen"
    /// The mini player stays above all other windows.
    public static let miniPlayerFloats = "miniPlayerFloats"
    /// The player in the menu bar (Mac) is shown; on by default.
    public static let showsMenuBarPlayer = "showsMenuBarPlayer"

    /// Albums and playlists kept offline download their new songs over cellular too (iOS), not only on Wi-Fi.
    public static let downloadOverCellular = "downloadOverCellular"
    /// Prefix of the per-server key (`keptOffline.<server ID>`): a dictionary with the IDs of the albums (`albums`) and playlists (`playlists`) kept offline.
    public static let keptOffline = "keptOffline"
}
