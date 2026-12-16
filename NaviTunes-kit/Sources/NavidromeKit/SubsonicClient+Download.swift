import Foundation

extension SubsonicClient {
    /// Downloads the unmodified original file of a song (`download` endpoint) to `destination`,
    /// replacing whatever is there.
    ///
    /// Over a `URLSession` the file is written in pieces as it arrives, so even large lossless files
    /// never sit in memory as a whole. Other transports (tests) deliver the body in one piece.
    /// - Parameter progress: After every piece: bytes received so far and the expected total, if the
    ///   server sent a length. Called from any thread.
    public func downloadSong(
        id: String,
        to destination: URL,
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64?) -> Void = { _, _ in }
    ) async throws {
        var request = URLRequest(url: downloadURL(songID: id))
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            if let session = transport as? URLSession {
                try await Self.stream(request, with: session, to: destination, progress: progress)
            } else {
                let (data, response) = try await transport.send(request)
                try Self.check(response, body: data)
                try data.write(to: destination)
                progress(Int64(data.count), Int64(data.count))
            }
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw NavidromeError.transport(error.code)
        }
    }

    private static func stream(
        _ request: URLRequest,
        with session: URLSession,
        to destination: URL,
        progress: @Sendable (Int64, Int64?) -> Void
    ) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        // Navidrome reports errors with status 200 and a JSON body instead of the file.
        if Self.isSubsonicResponse(http) || !(200..<300).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > 64 * 1024 { break }
            }
            try Self.check(http, body: body)
            throw NavidromeError.decoding(endpoint: "download", description: "Unexpected response")
        }

        let expected = http.expectedContentLength > 0 ? http.expectedContentLength : nil
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        let chunkSize = 256 * 1024
        var buffer = Data()
        buffer.reserveCapacity(chunkSize)
        var received: Int64 = 0
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= chunkSize {
                try Task.checkCancellation()
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                progress(received, expected)
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
        }
        try Task.checkCancellation()
        if let expected, received < expected {
            // The connection ended early without an error: the file is incomplete.
            throw NavidromeError.transport(.networkConnectionLost)
        }
        progress(received, expected)
    }

    private static func isSubsonicResponse(_ response: HTTPURLResponse) -> Bool {
        let contentType = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        return contentType.contains("json") || contentType.hasPrefix("text/xml")
    }

    /// Throws the error a response carries: a Subsonic error in the body or an HTTP status outside 2xx.
    private static func check(_ response: HTTPURLResponse, body: Data) throws {
        if isSubsonicResponse(response) {
            if let envelope = try? JSONDecoder.subsonic(payloadKey: nil).decode(ResponseEnvelope<NoPayload>.self, from: body),
               let error = envelope.response.error {
                throw NavidromeError.api(error)
            }
            if (200..<300).contains(response.statusCode) {
                throw NavidromeError.decoding(endpoint: "download", description: "The server sent no file")
            }
        }
        guard (200..<300).contains(response.statusCode) else {
            throw NavidromeError.http(statusCode: response.statusCode)
        }
    }
}
