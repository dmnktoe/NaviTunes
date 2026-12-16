import Foundation

/// Spricht die Subsonic-/OpenSubsonic-API eines Navidrome-Servers.
///
/// Der Client hält keinen Zustand außer der Konfiguration und kann von beliebigen Tasks
/// gleichzeitig benutzt werden.
public final class SubsonicClient: Sendable {
    /// Subsonic-API-Version, die der Client spricht.
    public static let apiVersion = "1.16.1"

    public let configuration: ServerConfiguration
    let transport: any HTTPTransport
    /// Ein Salt pro Client: so bleiben Cover- und Stream-URLs innerhalb einer Sitzung stabil
    /// (wichtig für Caches), ohne das Passwort preiszugeben.
    private let salt: String

    /// Eigene Sitzung ohne HTTP-Cache: API-Antworten sollen immer frisch sein.
    public static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        return URLSession(configuration: configuration)
    }()

    public init(configuration: ServerConfiguration, transport: any HTTPTransport = SubsonicClient.defaultSession) {
        self.configuration = configuration
        self.transport = transport
        self.salt = Authentication.makeSalt()
    }

    init(configuration: ServerConfiguration, transport: any HTTPTransport, salt: String) {
        self.configuration = configuration
        self.transport = transport
        self.salt = salt
    }

    // MARK: - URLs

    private var commonItems: [URLQueryItem] {
        var query = Query()
        switch configuration.credentials {
        case .password(let username, let password):
            query.add("u", username)
            query.add("t", Authentication.token(password: password, salt: salt))
            query.add("s", salt)
        case .apiKey(let key):
            query.add("apiKey", key)
        }
        query.add("v", Self.apiVersion)
        query.add("c", configuration.clientName)
        query.add("f", "json")
        return query.items
    }

    private func endpointURL(_ endpoint: String) -> URL {
        configuration.baseURL.appending(path: "rest/\(endpoint).view")
    }

    /// Vollständige URL samt Anmeldung, z. B. für Streams und Cover.
    func url(_ endpoint: String, _ query: Query = Query()) -> URL {
        let base = endpointURL(endpoint)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        components.percentEncodedQuery = Query.formEncoded(commonItems + query.items)
        return components.url ?? base
    }

    // MARK: - Anfragen

    enum Method { case get, post }

    /// Führt eine Anfrage aus und liefert die Daten unter `payloadKey` (oder `nil`, wenn der Server
    /// den Schlüssel weglässt, was Navidrome bei leeren Ergebnissen tut).
    func request<Payload: Decodable>(
        _ endpoint: String,
        _ query: Query = Query(),
        payloadKey: String?,
        method: Method = .get,
        as type: Payload.Type = Payload.self
    ) async throws -> (payload: Payload?, info: ServerInfo) {
        var request: URLRequest
        switch method {
        case .get:
            request = URLRequest(url: url(endpoint, query))
        case .post:
            // OpenSubsonic `formPost`: Parameter im Rumpf, damit lange Titellisten nicht an der URL-Länge scheitern.
            request = URLRequest(url: endpointURL(endpoint))
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Query.formEncoded(commonItems + query.items).utf8)
        }
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw NavidromeError.transport(error.code)
        }

        // Navidrome meldet Fehler mit Status 200 im JSON. Andere Statuscodes kommen meist von einem Proxy davor;
        // ist trotzdem eine Subsonic-Antwort dabei, ist die aussagekräftiger.
        let body: ResponseBody<Payload>
        do {
            body = try JSONDecoder.subsonic(payloadKey: payloadKey)
                .decode(ResponseEnvelope<Payload>.self, from: data)
                .response
        } catch {
            guard (200..<300).contains(response.statusCode) else {
                throw NavidromeError.http(statusCode: response.statusCode)
            }
            throw NavidromeError.decoding(endpoint: endpoint, description: String(describing: error))
        }

        if let error = body.error {
            throw NavidromeError.api(error)
        }
        guard body.isOK else {
            throw NavidromeError.api(SubsonicAPIError(code: 0, message: "Unbekannter Fehler"))
        }
        return (body.payload, body.info)
    }

    /// Anfrage, deren Daten vorhanden sein müssen.
    func require<Payload: Decodable>(
        _ endpoint: String,
        _ query: Query = Query(),
        payloadKey: String,
        method: Method = .get,
        as type: Payload.Type = Payload.self
    ) async throws -> Payload {
        guard let payload = try await request(endpoint, query, payloadKey: payloadKey, method: method, as: type).payload
        else { throw NavidromeError.missingPayload(endpoint: endpoint) }
        return payload
    }

    /// Anfrage ohne Rückgabedaten.
    func perform(_ endpoint: String, _ query: Query = Query(), method: Method = .get) async throws {
        _ = try await request(endpoint, query, payloadKey: nil, method: method, as: NoPayload.self)
    }
}
