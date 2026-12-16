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

/// A source whose bytes arrive bit by bit, as with a download.
/// Also remembers which positions were read.
final class TrickleSource: AudioByteSource, @unchecked Sendable {
    private let data: Data
    private let announcesSize: Bool
    private let condition = NSCondition()
    private var available: Int
    /// From this position on the bytes have arrived as well (as after a range request for the end of the file).
    private let tailStart: Int
    private var isCancelled = false
    private var isInterruptPending = false
    private(set) var requests: [Range<Int64>] = []

    /// - Parameters:
    ///   - initiallyAvailable: this many bytes are available at once; the rest comes with `deliver`.
    ///   - tailAvailable: this many bytes at the end of the file are available at once as well.
    ///   - announcesSize: `false` imitates a server that doesn't state the total size.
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

    /// Delivers the rest in portions on a dedicated thread.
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
        while available < end, Int(offset) < tailStart, !isCancelled {
            if isInterruptPending {
                isInterruptPending = false
                throw AudioSourceError.interrupted
            }
            condition.wait()
        }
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

    /// Same rules as `ProgressiveDownload`: a waiting read throws, or else the next one that has to wait.
    func interrupt() {
        condition.lock()
        isInterruptPending = true
        condition.broadcast()
        condition.unlock()
    }

    var availableFraction: Double? {
        announcesSize ? Double(availableBytes) / Double(max(data.count, 1)) : nil
    }
}

/// Everything a decoder delivers, as a sequence of samples of the first channel.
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

/// Runs blocking work on a dedicated thread so that tests don't tie up the Swift pool.
func onThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        Thread.detachNewThread {
            continuation.resume(with: Result { try work() })
        }
    }
}

/// Waits until `condition` holds, for at most `timeout`. Returns whether it held.
func eventually(within timeout: Duration = .seconds(5), _ condition: @Sendable () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return await condition()
}

/// A made-up server: answers requests to `stub.test` from memory, slowly if asked, with or without range
/// requests, and remembers what was requested.
final class StubServer: URLProtocol, @unchecked Sendable {
    struct Route: Sendable {
        var data = Data()
        var status = 200
        var contentType = "audio/flac"
        /// `false`: the server doesn't state the size (as when transcoding).
        var announcesLength = true
        var supportsRanges = true
        var chunk = 4_096
        /// Pause between two portions.
        var delay: TimeInterval = 0
        /// Pause between two portions of answers to range requests; `nil`: `delay`.
        var rangeDelay: TimeInterval?
        /// The connection ends after this many bytes of the answer, although more was announced.
        var truncatedAt: Int?
        /// How it ends at `truncatedAt`: `nil` quietly, as if everything had been sent; otherwise with this error.
        var failure: URLError.Code?
        /// Only this many requests (the first ones) break off at `truncatedAt`; later ones are answered in full.
        var brokenRequests = Int.max
        /// Requests with these numbers (counting from 0) fail at once, as without a network.
        var offline: Range<Int> = 0..<0
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var routes: [String: Route] = [:]
    nonisolated(unsafe) private static var rangeLog: [String: [String?]] = [:]
    nonisolated(unsafe) private static var deliveredLog: [String: Int] = [:]

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return configuration
    }

    /// Creates an address at which `route` answers.
    static func serve(_ route: Route) -> URL {
        let path = "/" + UUID().uuidString
        lock.withLock { routes[path] = route }
        return URL(string: "https://stub.test" + path)!
    }

    /// The `Range` headers of all requests to this address, in the order they arrived.
    static func ranges(for url: URL) -> [String?] {
        lock.withLock { rangeLog[url.path] ?? [] }
    }

    /// How many bytes of answers all requests to this address have delivered together.
    static func delivered(for url: URL) -> Int {
        lock.withLock { deliveredLog[url.path] ?? 0 }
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
        let index = Self.lock.withLock {
            let count = Self.rangeLog[url.path, default: []].count
            Self.rangeLog[url.path, default: []].append(range)
            return count
        }
        if route.offline.contains(index) {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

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
        let isBroken = route.truncatedAt != nil && index < route.brokenRequests
        if isBroken, let truncatedAt = route.truncatedAt { body = body.prefix(truncatedAt) }
        let delay = range == nil ? route.delay : (route.rangeDelay ?? route.delay)

        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        Thread.detachNewThread { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            var offset = 0
            while offset < body.count {
                if stopLock.withLock({ isStopped }) { return }
                let end = min(offset + route.chunk, body.count)
                client?.urlProtocol(self, didLoad: body.subdata(in: (body.startIndex + offset)..<(body.startIndex + end)))
                Self.lock.withLock { Self.deliveredLog[url.path, default: 0] += end - offset }
                offset = end
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            }
            if stopLock.withLock({ isStopped }) { return }
            if isBroken, let failure = route.failure {
                client?.urlProtocol(self, didFailWithError: URLError(failure))
            } else {
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    override func stopLoading() {
        stopLock.withLock { isStopped = true }
    }
}
