import Foundation

/// What to ask the server for when streaming a song: the original file, or a version it transcodes.
public struct StreamRequest: Sendable, Hashable {
    public var format: StreamFormat
    /// Upper limit in kbit/s, `nil` for none.
    public var maxBitRate: Int?

    public init(format: StreamFormat, maxBitRate: Int? = nil) {
        self.format = format
        self.maxBitRate = maxBitRate
    }

    /// The format a transcoded stream arrives in. Asked for explicitly rather than left to the server,
    /// whose default (often Opus) the player might not decode.
    public static let transcodedFormat = "mp3"
    /// The highest bit rate the server transcodes to.
    public static let transcodedMaximum = 320

    /// `true` if the server transcodes; the stream then arrives as `transcodedFormat`.
    public var isTranscoded: Bool {
        if case .transcoded = format { true } else { false }
    }

    /// Chooses the request for a song.
    /// - Parameters:
    ///   - needsTranscoding: the device can't decode the original.
    ///   - bitRate: the song's bit rate in kbit/s, `0` if unknown.
    ///   - limit: the chosen streaming quality in kbit/s, `nil` for the original.
    public static func plan(needsTranscoding: Bool, bitRate: Int, limit: Int?) -> StreamRequest {
        let limit = limit.flatMap { $0 > 0 ? $0 : nil }
        if needsTranscoding {
            return StreamRequest(
                format: .transcoded(transcodedFormat), maxBitRate: min(limit ?? transcodedMaximum, transcodedMaximum)
            )
        }
        guard let limit else { return StreamRequest(format: .original) }
        // Already within the limit: transcoding would only lose quality.
        if bitRate > 0, bitRate <= limit { return StreamRequest(format: .original) }
        return StreamRequest(format: .transcoded(transcodedFormat), maxBitRate: limit)
    }
}

extension SubsonicClient {
    /// URL for playing a song as `request` says.
    public func streamURL(songID: String, request: StreamRequest) -> URL {
        streamURL(songID: songID, format: request.format, maxBitRate: request.maxBitRate)
    }
}
