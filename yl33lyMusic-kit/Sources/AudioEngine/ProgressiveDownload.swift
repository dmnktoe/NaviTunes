import Foundation

public final class ProgressiveDownload: NSObject, AudioByteSource, URLSessionDataDelegate, @unchecked Sendable {
    public static let defaultSkipThreshold: Int64 = 512 * 1024
    public static let defaultMaximumWait: TimeInterval = 1
    public static let defaultRetryDelays: [TimeInterval] = [0.5, 1, 2, 4, 8]

    private static let minimumSkip: Int64 = 64 * 1024
    private static let rateWindow: Duration = .milliseconds(250)
    private static let aheadAttempts = 3

    private let condition = NSCondition()
    private let descriptor: Int32
    private let request: URLRequest
    private let session: URLSession
    private let skipThreshold: Int64
    private let maximumWait: TimeInterval
    private let retryDelays: [TimeInterval]

    private var mainTask: URLSessionDataTask?
    private var received: Int64 = 0
    private var mainOffset: Int64 = 0
    private var expected: Int64?
    private var isFinished = false
    private var failure: AudioSourceError?
    private var isErrorBody = false
    private var errorBody = Data()
    private var isResumption = false
    private var retryReason: AudioSourceError?
    private var failedAttempts = 0
    private var rateStart: (time: ContinuousClock.Instant, received: Int64)?
    private var isInterruptPending = false

    private struct Ahead {
        var task: URLSessionDataTask
        var start: Int64
        var received: Int64 = 0
        var isAccepted = false
        var isComplete = false
    }

    private var ahead: Ahead?
    private var supportsRanges = true
    private var aheadFailures = 0
    private var isCancelled = false

    public init(
        request: URLRequest, session: URLSession, skipThreshold: Int64 = ProgressiveDownload.defaultSkipThreshold,
        maximumWait: TimeInterval = ProgressiveDownload.defaultMaximumWait,
        retryDelays: [TimeInterval] = ProgressiveDownload.defaultRetryDelays
    ) throws {
        var template = Array((NSTemporaryDirectory() + "yl33lyMusic-XXXXXXXX").utf8CString)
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

    private func requestAheadIfUseful(at offset: Int64) {
        guard supportsRanges, !isCancelled, aheadFailures < Self.aheadAttempts, let expected, offset < expected else { return }
        let distance = offset - received
        guard distance > skipThreshold || waitWouldBeLong(for: distance) else { return }
        if let ahead, offset >= ahead.start, offset <= ahead.start + ahead.received + skipThreshold { return }
        ahead?.task.cancel()

        var partial = request
        partial.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        let task = session.dataTask(with: partial)
        task.delegate = self
        ahead = Ahead(task: task, start: offset)
        task.resume()
    }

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
        if type.hasPrefix("application/json") || type.contains("xml") || type.hasPrefix("text/") {
            isErrorBody = true
            completionHandler(.allow)
            return
        }
        if status == 206, isResumption {
            guard let start = Self.rangeStart(of: http), start <= received else {
                supportsRanges = false
                retryReason = .network(.cannotParseResponse)
                completionHandler(.cancel)
                return
            }
            mainOffset = start
        } else {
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

    private func adoptAheadIfReached() {
        guard let ahead, received >= ahead.start else { return }
        self.ahead = nil
        let end = ahead.start + ahead.received
        guard ahead.isAccepted, end > received else {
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

    private func completeMain() {
        if isErrorBody {
            failure = .server(Self.message(in: errorBody))
        } else if let expected, received < expected {
            resumeLater(failingWith: .network(.networkConnectionLost))
        } else {
            isFinished = true
        }
    }

    // MARK: - Resuming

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

    private static func rangeStart(of response: HTTPURLResponse?) -> Int64? {
        guard let value = response?.value(forHTTPHeaderField: "Content-Range")?.lowercased(), value.hasPrefix("bytes ") else {
            return nil
        }
        return Int64(value.dropFirst(6).prefix { $0 != "-" })
    }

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

