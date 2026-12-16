import Foundation

public struct StreamRequest: Sendable, Hashable {
    public var format: StreamFormat
    public var maxBitRate: Int?

    public init(format: StreamFormat, maxBitRate: Int? = nil) {
        self.format = format
        self.maxBitRate = maxBitRate
    }

    public static let transcodedFormat = "mp3"
    public static let transcodedMaximum = 320

    public var isTranscoded: Bool {
        if case .transcoded = format { true } else { false }
    }

    public static func plan(needsTranscoding: Bool, bitRate: Int, limit: Int?) -> StreamRequest {
        let limit = limit.flatMap { $0 > 0 ? $0 : nil }
        if needsTranscoding {
            return StreamRequest(
                format: .transcoded(transcodedFormat), maxBitRate: min(limit ?? transcodedMaximum, transcodedMaximum)
            )
        }
        guard let limit else { return StreamRequest(format: .original) }
        if bitRate > 0, bitRate <= limit { return StreamRequest(format: .original) }
        return StreamRequest(format: .transcoded(transcodedFormat), maxBitRate: limit)
    }
}

extension SubsonicClient {
    public func streamURL(songID: String, request: StreamRequest) -> URL {
        streamURL(songID: songID, format: request.format, maxBitRate: request.maxBitRate)
    }
}

