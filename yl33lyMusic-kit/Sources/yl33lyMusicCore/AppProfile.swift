import Foundation

public enum AppProfile {
    public static let bundleID = "dev.yl33ly.Music"

    public static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"

    public static let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"

    public static let repositoryURL = URL(string: "https://github.com/dmnktoe/yl33ly-music-player")!

    public static let issuesURL = URL(string: "https://github.com/dmnktoe/yl33ly-music-player/issues")!

    public static var releaseNotesURL: URL {
        URL(string: "https://github.com/dmnktoe/yl33ly-music-player/releases/tag/v\(version)")
            ?? URL(string: "https://github.com/dmnktoe/yl33ly-music-player/releases")!
    }

    public static let name: String? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["YL33LY_MUSIC_PROFILE"].flatMap { $0.isEmpty ? nil : $0 }
        #else
        nil
        #endif
    }()

    public static let defaults: UserDefaults = name.flatMap { UserDefaults(suiteName: "\(bundleID).\($0)") } ?? .standard

    public static let keychainService = name.map { "\(bundleID).\($0)" } ?? bundleID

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

    public static let assumedPlayable: Set<String> = {
        #if DEBUG
        let list = ProcessInfo.processInfo.environment["YL33LY_MUSIC_ASSUME_PLAYABLE"] ?? ""
        return Set(list.lowercased().split(separator: ",").map(String.init))
        #else
        []
        #endif
    }()

    public static let logsAudio: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["YL33LY_MUSIC_AUDIO_LOG"] == "1"
        #else
        false
        #endif
    }()

    public static let demoTrackCount: Int? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["YL33LY_MUSIC_DEMO_TRACKS"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        #else
        nil
        #endif
    }()
}

public enum SettingsKey {
    public static let account = "account"
    public static let accounts = "accounts"
    public static let activeAccount = "activeAccount"
    public static let accountNames = "accountNames"
    public static let syncOnActivate = "syncOnActivate"
    public static let historyStart = "historyStart"
    public static let coverCacheLimit = "coverCacheLimitMB"

    public static let defaultCoverCacheLimit = 1000
    public static let prefetchCovers = "prefetchAlbumCovers"

    public static let musicViewMode = "musicViewMode"
    public static let showColumnBrowser = "showColumnBrowser"
    public static let playlistCompactList = "playlistCompactList"
    public static let showPlaylistHeader = "showPlaylistHeader"
    public static let columnBrowserHeight = "columnBrowserHeight"
    public static let trackSortField = "trackSortField"
    public static let trackSortAscending = "trackSortAscending"
    public static let playlistSort = "playlistSort"
    public static let trackRowDensity = "trackRowDensity"
    public static let trackTextSize = "trackTextSize"
    public static let trackRowStripes = "trackRowStripes"
    public static let trackRowLines = "trackRowLines"
    public static let albumGridCoverSize = "albumGridCoverSize"
    public static let albumListCoverSize = "albumListCoverSize"
    public static let showMissingAlbumTracks = "showMissingAlbumTracks"
    public static let showFeaturedOnlyArtists = "showFeaturedOnlyArtists"
    public static let artistViewMode = "artistViewMode"
    public static let genreViewMode = "genreViewMode"
    public static let albumViewMode = "albumViewMode"
    public static let mobileAlbumLayout = "mobileAlbumLayout"
    public static let mobilePlaylistLayout = "mobilePlaylistLayout"
    public static let mobileArtistLayout = "mobileArtistLayout"
    public static let mobileRowDensity = "mobileRowDensity"
    public static let mobileRowSubtitle = "mobileRowSubtitle"
    public static let mobileRowArtwork = "mobileRowArtwork"
    public static let mobileRowDuration = "mobileRowDuration"
    public static let mobileRowFavorite = "mobileRowFavorite"
    public static let mobileRowSeparators = "mobileRowSeparators"
    public static let mobileAlbumColumns = "mobileAlbumColumns"
    public static let mobileAlbumColumnsRegular = "mobileAlbumColumnsRegular"
    public static let mobileTileTitles = "mobileTileTitles"
    public static let mobileHomeSections = "mobileHomeSections"
    public static let mobileHomeBrowse = "mobileHomeBrowse"
    public static let mobilePlayerBackground = "mobilePlayerBackground"
    public static let mobilePlayerProgress = "mobilePlayerProgress"
    public static let mobileShowsRemaining = "mobileShowsRemaining"
    public static let mobileAppearance = "mobileAppearance"
    public static let mobileStillArtwork = "mobileStillArtwork"
    public static let mobileTabs = "mobileTabs"

    public static let volume = "volume"
    #if os(iOS)
    public static let defaultVolume = 1.0
    #else
    public static let defaultVolume = 0.8
    #endif
    public static let shuffle = "shuffle"
    public static let repeatMode = "repeatMode"
    public static let showsRemainingTime = "showsRemainingTime"

    public static let crossfade = "crossfade"
    public static let crossfadeSeconds = "crossfadeSeconds"
    public static let defaultCrossfadeSeconds = 6.0
    public static let volumeAdjustment = "volumeAdjustment"
    public static let equalizer = "equalizer"
    public static let streamingQuality = "streamingQuality"
    public static let streamingQualityCellular = "streamingQualityCellular"

    public static let coverFlowHeight = "coverFlowHeight"
    public static let coverFlowAlbum = "coverFlowAlbum"

    public static let sidebarSelection = "sidebarSelection"
    public static let miniPlayerOpen = "miniPlayerOpen"
    public static let miniPlayerFloats = "miniPlayerFloats"
    public static let showsMenuBarPlayer = "showsMenuBarPlayer"
    public static let menuBarPlayerIcon = "menuBarPlayerIcon"
    public static let menuBarShowsTitle = "menuBarShowsTitle"
    public static let backgroundNotifications = "backgroundNotifications"
    public static let songNotifications = "songNotifications"

    public static let downloadOverCellular = "downloadOverCellular"
    public static let keptOffline = "keptOffline"
}

