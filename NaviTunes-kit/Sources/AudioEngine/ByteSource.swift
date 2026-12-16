import Foundation
import Synchronization

/// Why an audio source delivers no data.
public enum AudioSourceError: Error, Sendable, Equatable, LocalizedError {
    /// Playback of this song was canceled (another song, stop).
    case cancelled
    case http(statusCode: Int)
    /// The server sent an error message instead of audio.
    case server(String)
    case network(URLError.Code)
    /// Reading or writing the temporary file failed (`errno`).
    case io(Int32)
    /// A waiting read was woken by `AudioByteSource.interrupt()`, usually because of a seek. Not an error of the
    /// song: reading again works.
    case interrupted

    public var errorDescription: String? {
        switch self {
        case .cancelled: String(localized: "Canceled.", bundle: .module)
        case .http(let statusCode): String(localized: "The server responded with HTTP \(statusCode).", bundle: .module)
        case .server(let message): String(localized: "The server reports: \(message)", bundle: .module)
        case .network(let code):
            switch code {
            case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost:
                String(localized: "The server can’t be reached.", bundle: .module)
            default:
                String(localized: "Network error (\(code.rawValue)).", bundle: .module)
            }
        case .io(let code): String(localized: "The temporary file can’t be used (error \(Int(code))).", bundle: .module)
        case .interrupted: String(localized: "Interrupted.", bundle: .module)
        }
    }
}

/// The bytes of an audio file that may not have fully arrived yet.
///
/// The decoder reads from it as from a file. If a piece is still missing, `read` waits until it has loaded.
/// Both methods block and therefore belong on a dedicated thread, never in a Swift task.
public protocol AudioByteSource: AnyObject, Sendable {
    /// Total size in bytes. Waits until it is known.
    func size() throws -> Int64

    /// Reads up to `count` bytes from `offset`. Returns fewer only at the end of the data.
    func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int

    /// Stops loading and wakes waiting readers; they get `AudioSourceError.cancelled`.
    func cancel()

    /// Wakes a reader that is waiting for data that hasn't arrived; it throws `AudioSourceError.interrupted`.
    /// If no reader is waiting, the next read that would have to wait throws instead. Reads of data that is
    /// already here are not affected. A seek uses this so that it doesn't wait for bytes it no longer needs.
    func interrupt()

    /// Fraction of the data that has arrived (0 to 1); `nil` while the total size is unknown.
    var availableFraction: Double? { get }
}

extension AudioByteSource {
    /// Sources that never wait have nothing to wake.
    public func interrupt() {}
}

/// A complete file on disk.
public final class FileByteSource: AudioByteSource, Sendable {
    private let descriptor: Int32
    private let length: Int64
    private let isCancelled = Mutex(false)

    public init(url: URL) throws {
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY)
        guard descriptor >= 0 else { throw AudioSourceError.io(errno) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            let code = errno
            close(descriptor)
            throw AudioSourceError.io(code)
        }
        self.descriptor = descriptor
        length = Int64(info.st_size)
    }

    deinit {
        close(descriptor)
    }

    public func size() throws -> Int64 { length }

    public func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int {
        if isCancelled.withLock({ $0 }) { throw AudioSourceError.cancelled }
        return try readFully(descriptor, at: offset, into: buffer, count: count)
    }

    public func cancel() {
        isCancelled.withLock { $0 = true }
    }

    public var availableFraction: Double? { 1 }
}

/// Reads with `pread` until `count` bytes have been read or the file ends.
func readFully(_ descriptor: Int32, at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int {
    var done = 0
    while done < count {
        let result = pread(descriptor, buffer + done, count - done, offset + Int64(done))
        if result < 0 {
            if errno == EINTR { continue }
            throw AudioSourceError.io(errno)
        }
        if result == 0 { break }
        done += result
    }
    return done
}
