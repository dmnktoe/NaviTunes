import Foundation

/// Lädt einen Titel vom Server in eine Zwischendatei und stellt die schon geladenen Bytes sofort bereit.
///
/// Die Wiedergabe beginnt damit, bevor die Datei vollständig da ist. Der Hauptdownload läuft von vorn
/// nach hinten. Will der Decoder eine Stelle weit dahinter lesen, holt ein zweiter Abruf genau diesen
/// Abschnitt vorab (HTTP-Range). Das kommt häufiger vor, als man denkt: MP3 und Ogg sehen beim Öffnen
/// am Dateiende nach, M4A-Dateien tragen ihr Inhaltsverzeichnis oft dort, und beim Spulen nach vorn
/// ist es der Normalfall. Ohne den zweiten Abruf müsste in all diesen Fällen erst alles geladen sein.
///
/// Die Zwischendatei ist beim Anlegen schon aus dem Verzeichnis entfernt: Sie verschwindet von selbst,
/// sobald dieser Download freigegeben wird oder die App endet, und es bleibt nie etwas liegen.
public final class ProgressiveDownload: NSObject, AudioByteSource, URLSessionDataDelegate, @unchecked Sendable {
    /// Ab diesem Abstand zum Hauptdownload lohnt ein eigener Abruf; näher dran wird einfach gewartet.
    public static let defaultSkipThreshold: Int64 = 512 * 1024

    private let condition = NSCondition()
    private let descriptor: Int32
    private let request: URLRequest
    private let session: URLSession
    private let skipThreshold: Int64
    private var mainTask: URLSessionDataTask?

    // Alles Folgende nur unter `condition`.

    /// So viele Bytes ab dem Dateianfang sind da.
    private var received: Int64 = 0
    /// Gesamtgröße laut Server; `nil`, wenn er sie nicht nennt (etwa beim Umwandeln).
    private var expected: Int64?
    private var isFinished = false
    private var failure: AudioSourceError?
    /// Der Server schickt keine Audiodaten, sondern eine Meldung; sie wird hier gesammelt.
    private var isErrorBody = false
    private var errorBody = Data()

    /// Der vorab geholte Abschnitt: ab `start` sind `received` Bytes da.
    private struct Ahead {
        var task: URLSessionDataTask
        var start: Int64
        var received: Int64 = 0
        var isAccepted = false
    }

    private var ahead: Ahead?
    /// `false`, sobald der Server einen Teilabruf nicht wie gewünscht beantwortet hat.
    private var supportsRanges = true
    private var isCancelled = false

    /// - Parameter skipThreshold: siehe `defaultSkipThreshold`; Tests setzen ihn herab.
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
            // Was schon da ist, darf auch nach einem Fehler noch gelesen werden.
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

    /// Startet den Teilabruf ab `offset`, wenn die Stelle weit hinter dem Hauptdownload liegt und noch
    /// kein Abruf dorthin unterwegs ist. Nur unter `condition`.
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
            // Teilabruf: nur brauchbar, wenn der Server genau den gewünschten Abschnitt schickt.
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
        // Subsonic meldet Fehler als JSON oder XML mit Status 200.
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
                // Der Hauptdownload liefert die Stelle später ohnehin.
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

    /// Schreibt `data` an `offset` in die Zwischendatei. Liefert die Position dahinter, `nil` bei einem Fehler.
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
            // Ein abgebrochener oder gescheiterter Teilabruf ist kein Fehler des Titels: Dann wartet der
            // Leser eben auf den Hauptdownload.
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

    /// Der Fehlertext aus einer Subsonic-Antwort, sonst ein allgemeiner Hinweis.
    private static func message(in body: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let response = object["subsonic-response"] as? [String: Any],
           let error = response["error"] as? [String: Any],
           let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        return "Der Titel ist nicht abrufbar."
    }
}
