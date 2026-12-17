import Foundation
import Synchronization

public enum AudioSourceError: Error, Sendable, Equatable, LocalizedError {
    case cancelled
    case http(statusCode: Int)
    case server(String)
    case network(URLError.Code)
    case io(Int32)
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

public protocol AudioByteSource: AnyObject, Sendable {
    func size() throws -> Int64

    func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int

    func cancel()

    func interrupt()

    var availableFraction: Double? { get }
}

extension AudioByteSource {
    public func interrupt() {}
}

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

