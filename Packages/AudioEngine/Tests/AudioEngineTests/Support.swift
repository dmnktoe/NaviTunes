import AVFoundation
import Foundation
@testable import AudioEngine

enum Fixture {
    static func url(_ name: String) -> URL {
        Bundle.module.resourceURL!.appending(path: "Fixtures/\(name)")
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: url(name))
    }
}

/// Eine Quelle, deren Bytes erst nach und nach eintreffen, wie bei einem Download.
/// Merkt sich außerdem, welche Stellen gelesen wurden.
final class TrickleSource: AudioByteSource, @unchecked Sendable {
    private let data: Data
    private let announcesSize: Bool
    private let condition = NSCondition()
    private var available: Int
    /// Ab dieser Stelle sind die Bytes ebenfalls schon da (wie nach einem Teilabruf des Dateiendes).
    private let tailStart: Int
    private var isCancelled = false
    private(set) var requests: [Range<Int64>] = []

    /// - Parameters:
    ///   - initiallyAvailable: so viele Bytes sind sofort da; der Rest kommt mit `deliver`.
    ///   - tailAvailable: so viele Bytes am Dateiende sind ebenfalls sofort da.
    ///   - announcesSize: `false` ahmt einen Server nach, der die Gesamtgröße nicht nennt.
    init(data: Data, initiallyAvailable: Int = 0, tailAvailable: Int = 0, announcesSize: Bool = true) {
        self.data = data
        self.announcesSize = announcesSize
        tailStart = data.count - tailAvailable
        available = min(initiallyAvailable, data.count)
    }

    var availableBytes: Int {
        condition.lock()
        defer { condition.unlock() }
        return available
    }

    var highestRequestedByte: Int64 {
        condition.lock()
        defer { condition.unlock() }
        return requests.map(\.upperBound).max() ?? 0
    }

    func deliver(_ count: Int) {
        condition.lock()
        available = min(data.count, available + count)
        condition.broadcast()
        condition.unlock()
    }

    func deliverAll() {
        deliver(data.count)
    }

    /// Liefert den Rest in Portionen auf einem eigenen Thread.
    func deliverGradually(chunk: Int, every interval: TimeInterval) {
        Thread.detachNewThread { [self] in
            while availableBytes < data.count {
                Thread.sleep(forTimeInterval: interval)
                deliver(chunk)
            }
        }
    }

    func size() throws -> Int64 {
        condition.lock()
        defer { condition.unlock() }
        while !announcesSize, available < data.count, !isCancelled { condition.wait() }
        if isCancelled { throw AudioSourceError.cancelled }
        return Int64(data.count)
    }

    func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int {
        condition.lock()
        defer { condition.unlock() }
        requests.append(offset..<(offset + Int64(count)))
        let end = min(Int(offset) + count, data.count)
        while available < end, Int(offset) < tailStart, !isCancelled { condition.wait() }
        if isCancelled { throw AudioSourceError.cancelled }
        let length = max(0, end - Int(offset))
        if length > 0 {
            data.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), from: Int(offset)..<end)
        }
        return length
    }

    func cancel() {
        condition.lock()
        isCancelled = true
        condition.broadcast()
        condition.unlock()
    }

    var availableFraction: Double? {
        announcesSize ? Double(availableBytes) / Double(max(data.count, 1)) : nil
    }
}

/// Alles, was ein Decoder liefert, als eine Folge von Abtastwerten des ersten Kanals.
func decodeAll(_ decoder: AudioDecoder, chunk: AVAudioFrameCount = 4096) throws -> [Float] {
    var samples: [Float] = []
    while let buffer = try decoder.read(frames: chunk) {
        let channel = buffer.floatChannelData![0]
        samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
    return samples
}

func rms(_ samples: some Collection<Float>) -> Float {
    guard !samples.isEmpty else { return 0 }
    return (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
}

/// Führt blockierende Arbeit auf einem eigenen Thread aus, damit Tests nicht den Swift-Pool belegen.
func onThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        Thread.detachNewThread {
            continuation.resume(with: Result { try work() })
        }
    }
}

/// Wartet, bis `condition` zutrifft, höchstens `timeout` lang. Liefert, ob es zutraf.
func eventually(within timeout: Duration = .seconds(5), _ condition: @Sendable () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return await condition()
}

/// Ein Server zum Ausdenken: beantwortet Abrufe an `stub.test` aus dem Speicher, auf Wunsch langsam,
/// mit oder ohne Teilabrufe, und merkt sich, was gefragt wurde.
final class StubServer: URLProtocol, @unchecked Sendable {
    struct Route: Sendable {
        var data = Data()
        var status = 200
        var contentType = "audio/flac"
        /// `false`: Der Server nennt die Größe nicht (wie beim Umwandeln).
        var announcesLength = true
        var supportsRanges = true
        var chunk = 4_096
        /// Pause zwischen zwei Portionen.
        var delay: TimeInterval = 0
        /// Die Verbindung endet nach so vielen Bytes, obwohl mehr angekündigt war.
        var truncatedAt: Int?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var routes: [String: Route] = [:]
    nonisolated(unsafe) private static var rangeLog: [String: [String?]] = [:]

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return configuration
    }

    /// Legt eine Adresse an, unter der `route` antwortet.
    static func serve(_ route: Route) -> URL {
        let path = "/" + UUID().uuidString
        lock.withLock { routes[path] = route }
        return URL(string: "https://stub.test" + path)!
    }

    /// Die `Range`-Angaben aller Abrufe dieser Adresse, in der Reihenfolge ihres Eintreffens.
    static func ranges(for url: URL) -> [String?] {
        lock.withLock { rangeLog[url.path] ?? [] }
    }

    private let stopLock = NSLock()
    private var isStopped = false

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "stub.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let route = Self.lock.withLock({ Self.routes[url.path] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let range = request.value(forHTTPHeaderField: "Range")
        Self.lock.withLock { Self.rangeLog[url.path, default: []].append(range) }

        var body = route.data
        var status = route.status
        var headers = ["Content-Type": route.contentType]
        if route.supportsRanges, status == 200, let range, range.hasPrefix("bytes="),
           let start = Int(range.dropFirst(6).prefix { $0 != "-" }), start < body.count {
            headers["Content-Range"] = "bytes \(start)-\(body.count - 1)/\(body.count)"
            body = body.subdata(in: start..<body.count)
            status = 206
        }
        if route.announcesLength { headers["Content-Length"] = String(body.count) }
        if let truncatedAt = route.truncatedAt { body = body.prefix(truncatedAt) }

        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        Thread.detachNewThread { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            var offset = 0
            while offset < body.count {
                if stopLock.withLock({ isStopped }) { return }
                let end = min(offset + route.chunk, body.count)
                client?.urlProtocol(self, didLoad: body.subdata(in: (body.startIndex + offset)..<(body.startIndex + end)))
                offset = end
                if route.delay > 0 { Thread.sleep(forTimeInterval: route.delay) }
            }
            if stopLock.withLock({ isStopped }) { return }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        stopLock.withLock { isStopped = true }
    }
}
