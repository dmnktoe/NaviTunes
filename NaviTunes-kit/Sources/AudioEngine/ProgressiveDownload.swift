import Foundation

/// Downloads a song from the server into a temporary file and makes the bytes already loaded available at once.
///
/// This lets playback start before the file is complete. The main download runs from front to back. If
/// the decoder wants to read a position far beyond it, a second request fetches exactly that section
/// ahead of time (HTTP range). That happens more often than one would think: MP3 and Ogg look at the end
/// of the file when opening, M4A files often carry their table of contents there, and when seeking
/// forward it is the normal case. Without the second request, all of these cases would have to wait for
/// the whole file. Once the main download reaches the section fetched ahead, that request simply carries
/// on as the main download, so no byte is loaded twice.
///
/// If the connection breaks off, the download resumes from the first missing byte (again with a range
/// request) a few times with growing pauses before it gives up. Readers keep waiting meanwhile.
///
/// The temporary file is removed from its directory right after it is created: it disappears by itself
/// as soon as this download is released or the app quits, and nothing is ever left behind.
public final class ProgressiveDownload: NSObject, AudioByteSource, URLSessionDataDelegate, @unchecked Sendable {
    /// From this distance to the main download on, a separate request pays off; closer than that, it simply waits.
    public static let defaultSkipThreshold: Int64 = 512 * 1024
    /// Closer positions are also fetched separately if the main download would take longer than this to get
    /// there at its current speed.
    public static let defaultMaximumWait: TimeInterval = 1
    /// Pauses before the attempts to resume a broken connection; there are as many attempts as pauses.
    public static let defaultRetryDelays: [TimeInterval] = [0.5, 1, 2, 4, 8]

    /// Below this distance waiting is always fine, however slow the download.
    private static let minimumSkip: Int64 = 64 * 1024
    /// The speed of the main download is only trusted after it has been measured for this long.
    private static let rateWindow: Duration = .milliseconds(250)
    /// After this many failed range requests in a row, readers only wait for the main download.
    private static let aheadAttempts = 3

    private let condition = NSCondition()
    private let descriptor: Int32
    private let request: URLRequest
    private let session: URLSession
    private let skipThreshold: Int64
    private let maximumWait: TimeInterval
    private let retryDelays: [TimeInterval]

    // Everything below only under `condition`.

    /// The request currently loading from `received` on; `nil` while waiting to resume.
    private var mainTask: URLSessionDataTask?
    /// This many bytes from the start of the file have arrived.
    private var received: Int64 = 0
    /// Position in the file of the next byte the main request delivers. Lower than `received` only while
    /// a resumed request that started earlier (a server ignoring the range) delivers what is already here.
    private var mainOffset: Int64 = 0
    /// Total size according to the server; `nil` if it doesn't say (for example when transcoding).
    private var expected: Int64?
    private var isFinished = false
    private var failure: AudioSourceError?
    /// The server sends a message instead of audio data; it is collected here.
    private var isErrorBody = false
    private var errorBody = Data()
    /// The current main request continues an earlier one that broke off.
    private var isResumption = false
    /// The current main request answered unusably but may be tried again; the failure if no attempt is left.
    private var retryReason: AudioSourceError?
    /// Attempts to resume in a row that brought no new byte.
    private var failedAttempts = 0
    /// Where the speed of the main download is measured from.
    private var rateStart: (time: ContinuousClock.Instant, received: Int64)?
    /// A seek wants waiting readers to give up (see `interrupt()`).
    private var isInterruptPending = false

    /// The section fetched ahead: `received` bytes from `start` have arrived.
    private struct Ahead {
        var task: URLSessionDataTask
        var start: Int64
        var received: Int64 = 0
        var isAccepted = false
        /// The request has delivered everything it is going to.
        var isComplete = false
    }

    private var ahead: Ahead?
    /// `false` as soon as the server has not answered a range request as asked.
    private var supportsRanges = true
    private var aheadFailures = 0
    private var isCancelled = false

    /// - Parameters:
    ///   - skipThreshold: see `defaultSkipThreshold`; tests lower it.
    ///   - maximumWait: see `defaultMaximumWait`.
    ///   - retryDelays: see `defaultRetryDelays`; tests shorten them.
    public init(
        request: URLRequest, session: URLSession, skipThreshold: Int64 = ProgressiveDownload.defaultSkipThreshold,
        maximumWait: TimeInterval = ProgressiveDownload.defaultMaximumWait,
        retryDelays: [TimeInterval] = ProgressiveDownload.defaultRetryDelays
    ) throws {
        var template = Array((NSTemporaryDirectory() + "NaviTunes-XXXXXXXX").utf8CString)
        let descriptor = mkstemp(&template)
        guard descriptor >= 0 else { throw AudioSourceError.io(errno) }
        unlink(template)
        self.descriptor = descriptor
        self.request = request
        self.session = session
        self.skipThreshold = skipThreshold
        self.maximumWait = maximumWait
        self.retryDelays = retryDelays
        super.init()

        let task = session.dataTask(with: request)
        task.delegate = self
        condition.withLock { mainTask = task }
        task.resume()
    }

    deinit {
        mainTask?.cancel()
        ahead?.task.cancel()
        close(descriptor)
    }

    // MARK: - AudioByteSource

    public func size() throws -> Int64 {
        condition.lock()
        defer { condition.unlock() }
        while true {
            if let failure { throw failure }
            if let expected { return expected }
            if isFinished { return received }
            condition.wait()
        }
    }

    public func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws -> Int {
        condition.lock()
        var length = 0
        while true {
            var end = offset + Int64(count)
            if let expected { end = min(end, expected) }
            if isFinished { end = min(end, received) }
            length = Int(max(0, end - offset))
            if length == 0 { break }
            // What has already arrived may still be read after an error.
            if received >= end { break }
            if let ahead, ahead.isAccepted, offset >= ahead.start, ahead.start + ahead.received >= end { break }
            if let failure {
                condition.unlock()
                throw failure
            }
            if isInterruptPending {
                isInterruptPending = false
                condition.unlock()
                throw AudioSourceError.interrupted
            }
            requestAheadIfUseful(at: offset)
            condition.wait()
        }
        condition.unlock()
        guard length > 0 else { return 0 }
        return try readFully(descriptor, at: offset, into: buffer, count: length)
    }

    /// Starts the range request from `offset` if the position lies far beyond the main download and no
    /// request for it is underway yet. Only under `condition`.
    private func requestAheadIfUseful(at offset: Int64) {
        guard supportsRanges, !isCancelled, aheadFailures < Self.aheadAttempts, let expected, offset < expected else { return }
        let distance = offset - received
        guard distance > skipThreshold || waitWouldBeLong(for: distance) else { return }
        // A request that will get there soon enough is kept.
        if let ahead, offset >= ahead.start, offset <= ahead.start + ahead.received + skipThreshold { return }
        ahead?.task.cancel()

        var partial = request
        partial.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        let task = session.dataTask(with: partial)
        task.delegate = self
        ahead = Ahead(task: task, start: offset)
        task.resume()
    }

    /// Whether the main download, at its current speed, takes longer than `maximumWait` to cover `distance`.
    /// Only under `condition`.
    private func waitWouldBeLong(for distance: Int64) -> Bool {
        guard distance > Self.minimumSkip, let rateStart else { return false }
        let elapsed = ContinuousClock.now - rateStart.time
        guard elapsed >= Self.rateWindow else { return false }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        let rate = Double(received - rateStart.received) / seconds
        guard rate > 0 else { return true }
        return Double(distance) / rate > maximumWait
    }

    public func cancel() {
        condition.lock()
        isCancelled = true
        if failure == nil, !isFinished { failure = .cancelled }
        let tasks = [mainTask, ahead?.task]
        condition.broadcast()
        condition.unlock()
        for task in tasks { task?.cancel() }
    }

    public func interrupt() {
        condition.lock()
        isInterruptPending = true
        condition.broadcast()
        condition.unlock()
    }

    public var availableFraction: Double? {
        condition.lock()
        defer { condition.unlock() }
        if isFinished { return 1 }
        guard let expected, expected > 0 else { return nil }
        return min(1, Double(received) / Double(expected))
    }

    // MARK: - URLSessionDataDelegate

    public func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 200

        condition.lock()
        defer { condition.unlock() }

        if dataTask !== mainTask {
            // Range request: only usable if the server sends exactly the requested section.
            guard var ahead, ahead.task === dataTask else {
                completionHandler(.cancel)
                return
            }
            if status == 206, Self.rangeStart(of: http) == ahead.start {
                ahead.isAccepted = true
                self.ahead = ahead
                completionHandler(.allow)
            } else {
                supportsRanges = false
                self.ahead = nil
                condition.broadcast()
                completionHandler(.cancel)
            }
            return
        }

        let type = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard (200..<300).contains(status) else {
            if isResumption, Self.isTransient(status: status) {
                retryReason = .http(statusCode: status)
            } else if failure == nil {
                failure = .http(statusCode: status)
            }
            condition.broadcast()
            completionHandler(.cancel)
            return
        }
        // Subsonic reports errors as JSON or XML with status 200.
        if type.hasPrefix("application/json") || type.contains("xml") || type.hasPrefix("text/") {
            isErrorBody = true
            completionHandler(.allow)
            return
        }
        if status == 206, isResumption {
            // An answer starting after the first missing byte is useless; the next attempt then asks for the
            // whole file.
            guard let start = Self.rangeStart(of: http), start <= received else {
                supportsRanges = false
                retryReason = .network(.cannotParseResponse)
                completionHandler(.cancel)
                return
            }
            mainOffset = start
        } else {
            // The whole file (again, if the server ignores ranges): what is already here is skipped.
            mainOffset = 0
            if isResumption { supportsRanges = false }
            if expected == nil, response.expectedContentLength > 0 {
                expected = response.expectedContentLength
                condition.broadcast()
            }
        }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        condition.lock()
        defer { condition.unlock() }

        if dataTask !== mainTask {
            guard var ahead, ahead.task === dataTask, ahead.isAccepted else { return }
            if let position = write(data, at: ahead.start + ahead.received) {
                ahead.received = position - ahead.start
                self.ahead = ahead
                aheadFailures = 0
                condition.broadcast()
            } else {
                // The main download delivers this position later anyway.
                supportsRanges = false
                self.ahead = nil
                dataTask.cancel()
            }
            return
        }

        guard failure == nil else { return }
        if isErrorBody {
            if errorBody.count < 65_536 { errorBody.append(data) }
            return
        }
        // Skip what a resumed request delivers again.
        let skip = Int(min(max(received - mainOffset, 0), Int64(data.count)))
        mainOffset += Int64(data.count)
        guard skip < data.count else { return }
        let fresh = skip == 0 ? data : data.subdata(in: (data.startIndex + skip)..<data.endIndex)
        if let position = write(fresh, at: received) {
            if rateStart == nil { rateStart = (ContinuousClock.now, received) }
            received = position
            failedAttempts = 0
            adoptAheadIfReached()
        } else {
            failure = .io(errno)
            dataTask.cancel()
        }
        condition.broadcast()
    }

    /// Once the main download has reached the section fetched ahead, that request continues as the main
    /// download and the old one stops: otherwise both would load the same bytes. Only under `condition`.
    private func adoptAheadIfReached() {
        guard let ahead, received >= ahead.start else { return }
        self.ahead = nil
        let end = ahead.start + ahead.received
        guard ahead.isAccepted, end > received else {
            // The main download has caught up: the range request is superseded.
            ahead.task.cancel()
            return
        }
        mainTask?.cancel()
        received = end
        mainOffset = end
        rateStart = nil
        isResumption = true
        retryReason = nil
        if ahead.isComplete {
            mainTask = nil
            completeMain()
        } else {
            mainTask = ahead.task
        }
    }

    /// Writes `data` at `offset` into the temporary file. Returns the position after it, `nil` on error.
    private func write(_ data: Data, at offset: Int64) -> Int64? {
        var position = offset
        var failed = false
        for region in data.regions {
            region.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                var done = 0
                while done < bytes.count, !failed {
                    let result = pwrite(descriptor, base + done, bytes.count - done, position)
                    if result < 0 {
                        if errno != EINTR { failed = true }
                    } else {
                        done += result
                        position += Int64(result)
                    }
                }
            }
            if failed { return nil }
        }
        return position
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        condition.lock()
        defer {
            condition.broadcast()
            condition.unlock()
        }

        guard task === mainTask else {
            // A canceled or failed range request is not an error of the song: the reader then asks again or
            // waits for the main download.
            guard var ahead, ahead.task === task else { return }
            if let error {
                if (error as? URLError)?.code != .cancelled { aheadFailures += 1 }
                self.ahead = nil
            } else {
                ahead.isComplete = true
                self.ahead = ahead
                adoptAheadIfReached()
            }
            return
        }

        mainTask = nil
        guard failure == nil else { return }
        if let reason = retryReason {
            retryReason = nil
            resumeLater(failingWith: reason)
        } else if let error {
            let code = (error as? URLError)?.code ?? .unknown
            if code == .cancelled {
                failure = .cancelled
            } else if Self.isTransient(code) {
                resumeLater(failingWith: .network(code))
            } else {
                failure = .network(code)
            }
        } else {
            completeMain()
        }
    }

    /// The main request has ended without an error. Only under `condition`.
    private func completeMain() {
        if isErrorBody {
            failure = .server(Self.message(in: errorBody))
        } else if let expected, received < expected {
            // The connection ended early without saying so.
            resumeLater(failingWith: .network(.networkConnectionLost))
        } else {
            isFinished = true
        }
    }

    // MARK: - Resuming

    /// Tries again after the next pause, or fails with `error` if no attempt is left. Only under `condition`.
    private func resumeLater(failingWith error: AudioSourceError) {
        guard !isCancelled else { return }
        guard failedAttempts < retryDelays.count else {
            failure = error
            return
        }
        let delay = retryDelays[failedAttempts]
        failedAttempts += 1
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.resume()
        }
    }

    /// Requests the rest of the file from the first missing byte on.
    private func resume() {
        condition.lock()
        defer { condition.unlock() }
        guard !isCancelled, failure == nil, !isFinished, mainTask == nil else { return }
        var partial = request
        if supportsRanges, received > 0 {
            partial.setValue("bytes=\(received)-", forHTTPHeaderField: "Range")
        }
        isResumption = true
        isErrorBody = false
        errorBody = Data()
        rateStart = nil
        let task = session.dataTask(with: partial)
        task.delegate = self
        mainTask = task
        task.resume()
    }

    /// Network errors that may well be gone a moment later.
    private static func isTransient(_ code: URLError.Code) -> Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .internationalRoamingOff, .callIsActive, .dataNotAllowed:
            true
        default:
            false
        }
    }

    private static func isTransient(status: Int) -> Bool {
        [408, 429, 500, 502, 503, 504].contains(status)
    }

    /// The first byte of a `Content-Range: bytes 100-199/200` answer.
    private static func rangeStart(of response: HTTPURLResponse?) -> Int64? {
        guard let value = response?.value(forHTTPHeaderField: "Content-Range")?.lowercased(), value.hasPrefix("bytes ") else {
            return nil
        }
        return Int64(value.dropFirst(6).prefix { $0 != "-" })
    }

    /// The error text from a Subsonic response, otherwise a generic message.
    private static func message(in body: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let response = object["subsonic-response"] as? [String: Any],
           let error = response["error"] as? [String: Any],
           let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        return String(localized: "The song can’t be loaded from the server.", bundle: .module)
    }
}
