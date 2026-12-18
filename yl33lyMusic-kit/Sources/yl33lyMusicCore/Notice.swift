import AudioEngine
import Foundation
import NavidromeKit

public nonisolated enum Notice: Hashable, Sendable {
    case trackUnplayable(title: String, reason: String)
    case playbackStopped
    case stationUnplayable(name: String, stationID: String)
    case stationWithoutStream(name: String)
    case serverUnreachable(reason: String)
    case signInRejected
    case syncFailed(reason: String)
    case passwordNotSaved
    case downloadsFailed(count: Int, reason: String)
    case playlistEditFailed(PlaylistEdit, reason: String)
    case libraryEditFailed(LibraryEdit, reason: String)
    case smartPlaylistsNotSaved
    case addedToQueue(count: Int, placement: QueuePlacement)
    case addedToPlaylist(name: String, count: Int)
    case noSimilarSongs
    case playlistExportFailed(reason: String)
    case playlistFileUnreadable(reason: String)
    case playlistFileEmpty
    case playlistFileUnmatched

    public enum Severity: Int, Comparable, Sendable, CaseIterable {
        case info, success, warning, error

        public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum Action: Hashable, Sendable, Codable {
        case retrySync
        case signIn
        case retryStation(id: String)
    }

    public enum PlaylistEdit: Hashable, Sendable {
        case create, rename, delete, addSongs, change
    }

    public enum LibraryEdit: Hashable, Sendable {
        case rating, favorite
    }

    public enum QueuePlacement: Hashable, Sendable {
        case next, later
    }

    public enum Key: Hashable, Sendable {
        case playback, station, connection, sync, keychain, downloads, playlistEdit, libraryEdit
        case smartPlaylists, queue, playlistAdd, similarSongs, playlistFile
    }

    public var key: Key {
        switch self {
        case .trackUnplayable, .playbackStopped: .playback
        case .stationUnplayable, .stationWithoutStream: .station
        case .serverUnreachable, .signInRejected: .connection
        case .syncFailed: .sync
        case .passwordNotSaved: .keychain
        case .downloadsFailed: .downloads
        case .playlistEditFailed: .playlistEdit
        case .libraryEditFailed: .libraryEdit
        case .smartPlaylistsNotSaved: .smartPlaylists
        case .addedToQueue: .queue
        case .addedToPlaylist: .playlistAdd
        case .noSimilarSongs: .similarSongs
        case .playlistExportFailed, .playlistFileUnreadable, .playlistFileEmpty, .playlistFileUnmatched: .playlistFile
        }
    }

    public var severity: Severity {
        switch self {
        case .addedToQueue, .addedToPlaylist: .success
        case .noSimilarSongs: .info
        case .serverUnreachable, .passwordNotSaved, .stationWithoutStream, .playlistFileEmpty, .playlistFileUnmatched:
            .warning
        case .trackUnplayable, .playbackStopped, .stationUnplayable, .signInRejected, .syncFailed, .downloadsFailed,
             .playlistEditFailed, .libraryEditFailed, .smartPlaylistsNotSaved, .playlistExportFailed,
             .playlistFileUnreadable:
            .error
        }
    }

    public var systemImage: String {
        switch self {
        case .trackUnplayable: "play.slash.fill"
        case .playbackStopped: "stop.circle.fill"
        case .stationUnplayable, .stationWithoutStream: "antenna.radiowaves.left.and.right.slash"
        case .serverUnreachable: "wifi.slash"
        case .signInRejected: "lock.trianglebadge.exclamationmark.fill"
        case .syncFailed: "exclamationmark.arrow.triangle.2.circlepath"
        case .passwordNotSaved: "key.slash"
        case .downloadsFailed: "arrow.down.circle.badge.xmark"
        case .playlistEditFailed: "music.note.list"
        case .libraryEditFailed(.rating, _): "star.slash.fill"
        case .libraryEditFailed(.favorite, _): "heart.slash.fill"
        case .smartPlaylistsNotSaved: "gearshape.fill"
        case .addedToQueue(_, .next): "text.line.first.and.arrowtriangle.forward"
        case .addedToQueue(_, .later): "text.line.last.and.arrowtriangle.forward"
        case .addedToPlaylist: "text.badge.plus"
        case .noSimilarSongs: "sparkles"
        case .playlistExportFailed: "square.and.arrow.up.trianglebadge.exclamationmark"
        case .playlistFileUnreadable, .playlistFileEmpty, .playlistFileUnmatched: "doc.questionmark"
        }
    }

    public var title: String {
        switch self {
        case .trackUnplayable: String(localized: "Can’t Play Song")
        case .playbackStopped: String(localized: "Playback Stopped")
        case .stationUnplayable, .stationWithoutStream: String(localized: "Can’t Play Station")
        case .serverUnreachable: String(localized: "Server Unreachable")
        case .signInRejected: String(localized: "Sign-In Failed")
        case .syncFailed: String(localized: "Sync Failed")
        case .passwordNotSaved: String(localized: "Password Not Saved")
        case .downloadsFailed: String(localized: "Download Failed")
        case .playlistEditFailed: String(localized: "Playlist Not Saved")
        case .libraryEditFailed: String(localized: "Not Saved")
        case .smartPlaylistsNotSaved: String(localized: "Smart Playlists Not Saved")
        case .addedToQueue(_, .next): String(localized: "Playing Next")
        case .addedToQueue(_, .later): String(localized: "Added to Queue")
        case .addedToPlaylist(let name, _): String(localized: "Added to “\(name)”")
        case .noSimilarSongs: String(localized: "No Similar Songs")
        case .playlistExportFailed: String(localized: "Export Failed")
        case .playlistFileUnreadable, .playlistFileEmpty, .playlistFileUnmatched: String(localized: "Import Failed")
        }
    }

    public var message: String {
        switch self {
        case .trackUnplayable(let title, let reason):
            String(localized: "“\(title)” can’t be played. \(reason)")
        case .playbackStopped:
            String(localized: "Several songs in a row couldn’t be played.")
        case .stationUnplayable(let name, _):
            String(localized: "“\(name)” can’t be played right now.")
        case .stationWithoutStream(let name):
            String(localized: "“\(name)” has no stream address.")
        case .serverUnreachable(let reason):
            String(localized: "You’re seeing the library as it was last loaded. \(reason)")
        case .signInRejected:
            String(localized: "The server rejected the saved password.")
        case .syncFailed(let reason):
            reason
        case .passwordNotSaved:
            String(localized: "The password couldn’t be saved in the keychain. You’ll need to enter it again next time you open the app.")
        case .downloadsFailed(let count, let reason):
            count == 1
                ? String(localized: "A song couldn’t be downloaded. \(reason)")
                : String(localized: "\(count.formatted()) songs couldn’t be downloaded. \(reason)")
        case .playlistEditFailed(let edit, let reason):
            "\(edit.failure) \(reason)"
        case .libraryEditFailed(let edit, let reason):
            "\(edit.failure) \(reason)"
        case .smartPlaylistsNotSaved:
            String(localized: "The smart playlists couldn’t be saved on this device.")
        case .addedToQueue(let count, _):
            count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        case .addedToPlaylist(_, let count):
            count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        case .noSimilarSongs:
            String(localized: "There’s nothing like this song in your library yet.")
        case .playlistExportFailed(let reason):
            String(localized: "The playlist couldn’t be exported. \(reason)")
        case .playlistFileUnreadable(let reason):
            String(localized: "The file couldn’t be read. \(reason)")
        case .playlistFileEmpty:
            String(localized: "The file contains no songs.")
        case .playlistFileUnmatched:
            String(localized: "None of the songs in the file were found in the library.")
        }
    }

    public var action: Action? {
        switch self {
        case .serverUnreachable, .syncFailed: .retrySync
        case .signInRejected: .signIn
        case .stationUnplayable(_, let id): .retryStation(id: id)
        default: nil
        }
    }

    public var isWorthSystemNotification: Bool {
        switch self {
        case .syncFailed, .signInRejected, .downloadsFailed, .playbackStopped, .stationUnplayable: true
        default: false
        }
    }
}

nonisolated extension Notice.Action {
    public var title: String {
        switch self {
        case .retrySync, .retryStation: String(localized: "Retry")
        case .signIn: String(localized: "Sign In")
        }
    }

    public var systemImage: String? {
        switch self {
        case .retrySync, .retryStation: "arrow.clockwise"
        case .signIn: nil
        }
    }
}

nonisolated extension Notice.PlaylistEdit {
    var failure: String {
        switch self {
        case .create: String(localized: "The playlist couldn’t be created.")
        case .rename: String(localized: "The playlist couldn’t be renamed.")
        case .delete: String(localized: "The playlist couldn’t be deleted.")
        case .addSongs: String(localized: "The songs couldn’t be added.")
        case .change: String(localized: "The playlist couldn’t be changed.")
        }
    }
}

nonisolated extension Notice.LibraryEdit {
    var failure: String {
        switch self {
        case .rating: String(localized: "The rating couldn’t be saved.")
        case .favorite: String(localized: "The favorite couldn’t be saved.")
        }
    }
}

// MARK: - Errors

nonisolated extension Notice {
    public static func sync(_ error: any Error) -> Notice? {
        if error is CancellationError { return nil }
        if let error = error as? NavidromeError {
            if error.isAuthenticationFailure { return .signInRejected }
            if error.isConnectivityProblem { return .serverUnreachable(reason: error.localizedDescription) }
        }
        return .syncFailed(reason: error.localizedDescription)
    }

    public static func playback(_ failure: AudioPlayer.Failure, title: String) -> Notice {
        .trackUnplayable(title: title, reason: failure.message)
    }

    public static func playlistEdit(_ edit: PlaylistEdit, _ error: any Error) -> Notice {
        if let error = error as? NavidromeError, error.isAuthenticationFailure { return .signInRejected }
        return .playlistEditFailed(edit, reason: error.localizedDescription)
    }

    public static func libraryEdit(_ edit: LibraryEdit, _ error: any Error) -> Notice {
        if let error = error as? NavidromeError, error.isAuthenticationFailure { return .signInRejected }
        return .libraryEditFailed(edit, reason: error.localizedDescription)
    }

    public static func downloads(failed count: Int, reason: String) -> Notice {
        .downloadsFailed(count: max(count, 1), reason: reason)
    }
}
