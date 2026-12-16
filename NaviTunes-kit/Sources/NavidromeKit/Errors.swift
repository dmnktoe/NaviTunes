import Foundation

/// Everything that can go wrong with a request to the server.
public enum NavidromeError: Error, Sendable, Hashable {
    /// The server answered but reported a Subsonic error.
    case api(SubsonicAPIError)
    /// HTTP status outside 2xx (for example a reverse proxy error).
    case http(statusCode: Int)
    /// No connection, timeout, TLS problem and so on.
    case transport(URLError.Code)
    /// The response was not valid Subsonic JSON.
    case decoding(endpoint: String, description: String)
    /// The response was fine but did not contain the expected data.
    case missingPayload(endpoint: String)
}

/// Error from the `error` field of a Subsonic response.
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
    /// `true` if the user name, password or API key was rejected.
    public var isAuthenticationFailure: Bool {
        guard case .api(let error) = self else { return false }
        return error.kind == .wrongCredentials || error.kind == .invalidAPIKey
    }

    /// `true` if the server cannot be reached right now (as opposed to a bad request).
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
            case .wrongCredentials: String(localized: "The user name or password is incorrect.", bundle: .module)
            case .invalidAPIKey: String(localized: "The API key is invalid.", bundle: .module)
            case .notAuthorized: String(localized: "Your user is not allowed to do this.", bundle: .module)
            case .notFound: String(localized: "Not found: \(error.message)", bundle: .module)
            default: String(localized: "The server reported an error (\(error.code)): \(error.message)", bundle: .module)
            }
        case .http(let statusCode):
            String(localized: "The server responded with HTTP status \(statusCode).", bundle: .module)
        case .transport(let code):
            switch code {
            case .notConnectedToInternet, .networkConnectionLost:
                String(localized: "No network connection.", bundle: .module)
            case .timedOut:
                String(localized: "The server is not responding (timed out).", bundle: .module)
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                String(localized: "The server cannot be reached.", bundle: .module)
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                String(localized: "The secure connection to the server failed.", bundle: .module)
            case .appTransportSecurityRequiresSecureConnection:
                String(localized: "Unencrypted connections (http) are only allowed on the local network.", bundle: .module)
            default: String(localized: "Connection error (\(code.rawValue)).", bundle: .module)
            }
        case .decoding(let endpoint, _):
            String(localized: "The server’s response to “\(endpoint)” could not be read. Is this a Navidrome server?", bundle: .module)
        case .missingPayload(let endpoint):
            String(localized: "The server’s response to “\(endpoint)” was incomplete.", bundle: .module)
        }
    }
}
