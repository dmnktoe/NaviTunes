import Foundation

/// Talks to the Subsonic / OpenSubsonic API of a Navidrome server.
///
/// The client holds no state besides its configuration and can be used from any number
/// of tasks at the same time.
public final class SubsonicClient: Sendable {
    /// Subsonic API version the client speaks.
    public static let apiVersion = "1.16.1"

    public let configuration: ServerConfiguration
    let transport: any HTTPTransport
    /// One salt per client: this keeps cover and stream URLs stable within a session
    /// (important for caches) without revealing the password.
    private let salt: String

    /// Dedicated session without an HTTP cache: API responses should always be fresh.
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

    /// Complete URL including authentication, for example for streams and covers.
    func url(_ endpoint: String, _ query: Query = Query()) -> URL {
        let base = endpointURL(endpoint)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        components.percentEncodedQuery = Query.formEncoded(commonItems + query.items)
        return components.url ?? base
    }

    // MARK: - Requests

    enum Method { case get, post }

    /// Performs a request and returns the data under `payloadKey` (or `nil` if the server
    /// omits the key, which Navidrome does for empty results).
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
            // OpenSubsonic `formPost`: parameters in the body so long song lists do not hit the URL length limit.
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

        // Navidrome reports errors with status 200 in the JSON. Other status codes usually come from a proxy
        // in front of it; if a Subsonic response is included anyway, it is more informative.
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
            throw NavidromeError.api(SubsonicAPIError(code: 0, message: String(localized: "Unknown error", bundle: .module)))
        }
        return (body.payload, body.info)
    }

    /// Request whose data must be present.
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

    /// Request without response data.
    func perform(_ endpoint: String, _ query: Query = Query(), method: Method = .get) async throws {
        _ = try await request(endpoint, query, payloadKey: nil, method: method, as: NoPayload.self)
    }
}
