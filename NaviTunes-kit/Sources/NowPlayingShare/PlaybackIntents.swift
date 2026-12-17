#if os(iOS)
import AppIntents

public enum PlaybackRemoteCommand: Sendable, Equatable {
    case togglePlayPause
    case next
    case playAlbum(String)
    case playSong(String)
}

@MainActor
public enum PlaybackRemote {
    public static var handler: ((PlaybackRemoteCommand) async -> Void)?

    static func run(_ command: PlaybackRemoteCommand) async {
        await handler?(command)
    }
}

public struct TogglePlaybackIntent: AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Play or Pause"
    public static let isDiscoverable = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await PlaybackRemote.run(.togglePlayPause)
        return .result()
    }
}

public struct NextTrackIntent: AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Next Song"
    public static let isDiscoverable = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await PlaybackRemote.run(.next)
        return .result()
    }
}

public struct PlayAlbumIntent: AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Play Album"
    public static let isDiscoverable = false

    @Parameter(title: "Album")
    public var albumID: String

    public init() {}

    public init(albumID: String) {
        self.albumID = albumID
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await PlaybackRemote.run(.playAlbum(albumID))
        return .result()
    }
}

public struct PlaySongIntent: AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Play Song"
    public static let isDiscoverable = false

    @Parameter(title: "Song")
    public var songID: String

    public init() {}

    public init(songID: String) {
        self.songID = songID
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await PlaybackRemote.run(.playSong(songID))
        return .result()
    }
}
#endif
