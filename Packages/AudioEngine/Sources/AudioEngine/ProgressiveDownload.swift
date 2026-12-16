import Foundation

/// Downloads a song from the server into a temporary file and makes the bytes already loaded available at once.
///
/// This lets playback start before the file is complete. The main download runs from front to back. If
/// the decoder wants to read a position far beyond it, a second request fetches exactly that section
/// ahead of time (HTTP range). That happens more often than one would think: MP3 and Ogg look at the end
/// of the file when opening, M4A files often carry their table of contents there, and when seeking
/// forward it is the normal case. Without the second request, all of these cases would have to wait for
/// the whole file.
///
/// The temporary file is removed from its directory right after it is created: it disappears by itself
/// as soon as this download is released or the app quits, and nothing is ever left behind.
public final class ProgressiveDownload: NSObject, AudioByteSource, URLSessionDataDelegate, @unchecked Sendable {
    /// From this distance to the main download on, a separate request pays off; closer than that, it simply waits.
    public static let defaultSkipThreshold: Int64 = 512 * 1024

    private let condition = NSCondition()
    private let descriptor: Int32
    private let request: URLRequest
    private let session: URLSession
    private let skipThreshold: Int64
    private var mainTask: URLSessionDataTask?

    // Everything below only under `condition`.

    /// This many bytes from the start of the file have arrived.
    private var received: Int64 = 0
    /// Total size according to the server; `nil` if it doesn't say (for example when transcoding).
    private var expected: Int64?
    private var isFinished = false
    private var failure: AudioSourceError?
    /// The server sends a message instead of audio data; it is collected here.
    private var isErrorBody = false
    private var errorBody = Data()

    /// The section fetched ahead: `received` bytes from `start` have arrived.
    private struct Ahead {
        var task: URLSessionDataTask
        var start: Int64
        var received: Int64 = 0
        var isAccepted = false
    }

    private var ahead: Ahead?
    /// `false` as soon as the server has not answered a range request as asked.
    private var supportsRanges = true
    private var isCancelled = false

    /// - Parameter skipThreshold: see `defaultSkipThreshold`; tests lower it.
    public init(request: URLRequest, session: URLSession, skipThreshold: Int64 = ProgressiveDownload.defaultSkipThreshold) throws {
        var template = Array((NSTemporaryDirectory() + "NaviTunes-XXXXXXXX").utf8CString)
        let descriptor = mkstemp(&template)
        guard descriptor >= 0 else { throw AudioSourceError.io(errno) }
        unlink(template)
        self.descriptor = descriptor
        self.request = request
        self.session = session
        self.skipThreshold = skipThreshold
        super.init()

        let task = session.dataTask(with: request)
        task.delegate = self
        mainTask = task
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
        guard supportsRanges, !isCancelled, let expected, offset < expected, offset > received + skipThreshold else { return }
        if let ahead, offset >= ahead.start { return }
        ahead?.task.cancel()

        var partial = request
        partial.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        let task = session.dataTask(with: partial)
        task.delegate = self
        ahead = Ahead(task: task, start: offset)
        task.resume()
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
            let range = http?.value(forHTTPHeaderField: "Content-Range") ?? ""
            if status == 206, range.lowercased().hasPrefix("bytes \(ahead.start)-") {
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
            if failure == nil { failure = .http(statusCode: status) }
            condition.broadcast()
            completionHandler(.cancel)
            return
        }
        // Subsonic reports errors as JSON or XML with status 200.
        if type.hasPrefix("application/json") || type.contains("xml") || type.hasPrefix("text/") {
            isErrorBody = true
        } else if response.expectedContentLength > 0 {
            expected = response.expectedContentLength
            condition.broadcast()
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
        if let position = write(data, at: received) {
            received = position
        } else {
            failure = .io(errno)
            dataTask.cancel()
        }
        condition.broadcast()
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

        if task !== mainTask {
            // A canceled or failed range request is not an error of the song: the reader then simply
            // waits for the main download.
            if let ahead, ahead.task === task, error != nil {
                if (error as? URLError)?.code != .cancelled { supportsRanges = false }
                self.ahead = nil
            }
            return
        }

        guard failure == nil else { return }
        if let error {
            let code = (error as? URLError)?.code ?? .unknown
            failure = code == .cancelled ? .cancelled : .network(code)
        } else if isErrorBody {
            failure = .server(Self.message(in: errorBody))
        } else if let expected, received < expected {
            failure = .network(.networkConnectionLost)
        } else {
            isFinished = true
        }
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
