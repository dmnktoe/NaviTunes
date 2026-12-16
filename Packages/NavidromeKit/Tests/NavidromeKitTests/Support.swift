import Foundation
import Synchronization
@testable import NavidromeKit

/// Ersetzt das Netzwerk: liefert vorbereitete Antworten und merkt sich die Anfragen.
final class MockTransport: HTTPTransport {
    struct Stub: Sendable {
        var data: Data
        var status = 200
        var contentType = "application/json"
    }

    private let requests = Mutex<[URLRequest]>([])
    private let handler: @Sendable (URLRequest) throws -> Stub

    init(_ handler: @escaping @Sendable (URLRequest) throws -> Stub) {
        self.handler = handler
    }

    var recorded: [URLRequest] { requests.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        let stub = try handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(filePath: "/"),
            statusCode: stub.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": stub.contentType]
        )!
        return (stub.data, response)
    }
}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Fixtures/\(name).json"])
        }
        return try Data(contentsOf: url)
    }
}

enum TestServer {
    static let configuration = ServerConfiguration(
        baseURL: URL(string: "https://musik.example.com")!,
        username: "anna",
        password: "sesame"
    )

    /// Client, der auf jede Anfrage mit der genannten Fixture antwortet.
    static func client(fixture name: String) throws -> (SubsonicClient, MockTransport) {
        let data = try Fixture.data(name)
        return client { _ in .init(data: data) }
    }

    static func client(
        configuration: ServerConfiguration = configuration,
        _ handler: @escaping @Sendable (URLRequest) throws -> MockTransport.Stub
    ) -> (SubsonicClient, MockTransport) {
        let transport = MockTransport(handler)
        return (SubsonicClient(configuration: configuration, transport: transport, salt: "c19b2d"), transport)
    }
}

extension URLRequest {
    /// Parameter der Anfrage, egal ob in der URL (GET) oder im Rumpf (POST).
    var parameters: [String: [String]] {
        var encoded = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.percentEncodedQuery } ?? ""
        if let body = httpBody, let text = String(data: body, encoding: .utf8) {
            encoded += (encoded.isEmpty ? "" : "&") + text
        }
        var result: [String: [String]] = [:]
        for pair in encoded.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(parts[0]).removingPercentEncoding ?? ""
            let value = parts.count > 1 ? String(parts[1]).removingPercentEncoding ?? "" : ""
            result[name, default: []].append(value)
        }
        return result
    }
}
