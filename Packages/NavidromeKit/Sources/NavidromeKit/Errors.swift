import Foundation

/// Alles, was bei einer Anfrage an den Server schiefgehen kann.
public enum NavidromeError: Error, Sendable, Hashable {
    /// Der Server hat geantwortet, aber einen Subsonic-Fehler gemeldet.
    case api(SubsonicAPIError)
    /// HTTP-Status außerhalb von 2xx (z. B. Reverse-Proxy-Fehler).
    case http(statusCode: Int)
    /// Keine Verbindung, Zeitüberschreitung, TLS-Problem usw.
    case transport(URLError.Code)
    /// Die Antwort war kein gültiges Subsonic-JSON.
    case decoding(endpoint: String, description: String)
    /// Die Antwort war in Ordnung, enthielt aber die erwarteten Daten nicht.
    case missingPayload(endpoint: String)
}

/// Fehler aus dem `error`-Feld einer Subsonic-Antwort.
public struct SubsonicAPIError: Error, Sendable, Hashable, Decodable {
    public enum Kind: Sendable, Hashable {
        case generic
        case missingParameter
        case clientTooOld
        case serverTooOld
        case wrongCredentials
        case tokenAuthenticationUnsupported
        case authenticationMechanismUnsupported
        case conflictingAuthentication
        case invalidAPIKey
        case notAuthorized
        case trialExpired
        case notFound
        case unknown
    }

    public let code: Int
    public let message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decodeIfPresent(Int.self, forKey: .code) ?? 0
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case code, message }

    public var kind: Kind {
        switch code {
        case 0: .generic
        case 10: .missingParameter
        case 20: .clientTooOld
        case 30: .serverTooOld
        case 40: .wrongCredentials
        case 41: .tokenAuthenticationUnsupported
        case 42: .authenticationMechanismUnsupported
        case 43: .conflictingAuthentication
        case 44: .invalidAPIKey
        case 50: .notAuthorized
        case 60: .trialExpired
        case 70: .notFound
        default: .unknown
        }
    }
}

extension NavidromeError {
    /// `true`, wenn Benutzername, Passwort oder API-Schlüssel abgelehnt wurden.
    public var isAuthenticationFailure: Bool {
        guard case .api(let error) = self else { return false }
        return error.kind == .wrongCredentials || error.kind == .invalidAPIKey
    }

    /// `true`, wenn der Server gerade nicht erreichbar ist (im Unterschied zu einer falschen Anfrage).
    public var isConnectivityProblem: Bool {
        switch self {
        case .transport: true
        case .http(let status): status >= 500
        default: false
        }
    }
}

extension NavidromeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .api(let error):
            switch error.kind {
            case .wrongCredentials: "Benutzername oder Passwort ist falsch."
            case .invalidAPIKey: "Der API-Schlüssel ist ungültig."
            case .notAuthorized: "Dein Benutzer darf das nicht."
            case .notFound: "Nicht gefunden: \(error.message)"
            default: "Der Server meldet einen Fehler (\(error.code)): \(error.message)"
            }
        case .http(let statusCode):
            "Der Server hat mit HTTP-Status \(statusCode) geantwortet."
        case .transport(let code):
            switch code {
            case .notConnectedToInternet, .networkConnectionLost: "Keine Netzwerkverbindung."
            case .timedOut: "Der Server antwortet nicht (Zeitüberschreitung)."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: "Der Server ist nicht erreichbar."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                "Die sichere Verbindung zum Server ist fehlgeschlagen."
            case .appTransportSecurityRequiresSecureConnection:
                "Unverschlüsselte Verbindungen (http) sind nur im lokalen Netzwerk erlaubt."
            default: "Verbindungsfehler (\(code.rawValue))."
            }
        case .decoding(let endpoint, _):
            "Die Antwort des Servers auf „\(endpoint)“ war nicht lesbar. Ist das ein Navidrome-Server?"
        case .missingPayload(let endpoint):
            "Die Antwort des Servers auf „\(endpoint)“ war unvollständig."
        }
    }
}
