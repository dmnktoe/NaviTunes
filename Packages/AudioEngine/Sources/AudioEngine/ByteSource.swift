import Foundation

/// Warum eine Audioquelle keine Daten liefert.
public enum AudioSourceError: Error, Sendable, Equatable, LocalizedError {
    /// Die Wiedergabe dieses Titels wurde abgebrochen (anderer Titel, Stopp).
    case cancelled
    case http(statusCode: Int)
    /// Der Server hat statt Audio eine Fehlermeldung geschickt.
    case server(String)
    case network(URLError.Code)
    /// Lesen oder Schreiben der Zwischendatei ist fehlgeschlagen (`errno`).
    case io(Int32)

    public var errorDescription: String? {
        switch self {
        case .cancelled: "Abgebrochen."
        case .http(let statusCode): "Der Server antwortet mit HTTP \(statusCode)."
        case .server(let message): "Der Server meldet: \(message)"
        case .network(let code):
            switch code {
            case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost:
                "Der Server ist nicht erreichbar."
            default:
                "Netzwerkfehler (\(code.rawValue))."
            }
        case .io(let code): "Die Zwischendatei ist nicht benutzbar (Fehler \(code))."
        }
    }
}

/// Die Bytes einer Audiodatei, die vielleicht noch nicht vollständig da sind.
///
/// Der Decoder liest daraus wie aus einer Datei. Fehlt ein Stück noch, wartet `read`, bis es geladen ist.
/// Beide Methoden blockieren und gehören deshalb auf einen eigenen Thread, nie in eine Swift-Task.
public protocol AudioByteSource: AnyObject, Sendable {
    /// Gesamtgröße in Bytes. Wartet, bis sie feststeht.
    func size() throws -> Int64

    /// Liest bis zu `count` Bytes ab `offset`. Liefert weniger nur am Ende der Daten.
    func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int

    /// Beendet das Laden und weckt wartende Leser; sie bekommen `AudioSourceError.cancelled`.
    func cancel()

    /// Anteil der Daten, der schon da ist (0 bis 1); `nil`, solange die Gesamtgröße unbekannt ist.
    var availableFraction: Double? { get }
}

/// Eine vollständige Datei auf der Platte.
public final class FileByteSource: AudioByteSource, @unchecked Sendable {
    private let descriptor: Int32
    private let length: Int64
    private let state = NSLock()
    private var isCancelled = false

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
        if state.withLock({ isCancelled }) { throw AudioSourceError.cancelled }
        return try readFully(descriptor, at: offset, into: buffer, count: count)
    }

    public func cancel() {
        state.withLock { isCancelled = true }
    }

    public var availableFraction: Double? { 1 }
}

/// Liest mit `pread`, bis `count` Bytes da sind oder die Datei endet.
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
