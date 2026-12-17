import Foundation

/// Une erreur de l'API, classée selon ce que le client doit en faire.
public struct APIError: Error, Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// Pas de réseau ou réponse jamais arrivée : on réessaiera.
        case transport
        /// Aucune session : il faut se connecter.
        case notSignedIn
        /// 401 même après un rafraîchissement de la session.
        case unauthorized
        /// 400 : `payload.fieldErrors` dit quels champs.
        case validation
        case forbidden
        case notFound
        /// 409 : le serveur a une version plus récente.
        case conflict
        /// 429 : attendre `retryAfter` secondes.
        case rateLimited
        /// 5xx : panne, réessayer plus tard.
        case server
        case unexpectedStatus
        /// La réponse ne ressemble pas à ce qu'on attendait.
        case decoding
    }

    public let kind: Kind
    public let status: Int?
    public let payload: APIErrorPayload?
    public let retryAfter: TimeInterval?
    public let detail: String?

    public init(kind: Kind, status: Int? = nil, payload: APIErrorPayload? = nil, retryAfter: TimeInterval? = nil, detail: String? = nil) {
        self.kind = kind
        self.status = status
        self.payload = payload
        self.retryAfter = retryAfter
        self.detail = detail
    }

    /// À garder dans les journaux : il retrouve la requête côté serveur.
    public var requestId: String? { payload?.requestId }

    /// Vrai si la même requête a une chance de passer plus tard sans rien changer.
    public var isTemporary: Bool {
        switch kind {
        case .transport, .rateLimited, .server: return true
        default: return false
        }
    }

    public static func from(response: HTTPResponse) -> APIError {
        let payload = try? JSONCoding.decoder.decode(APIErrorPayload.self, from: response.body)
        let kind: Kind
        switch response.status {
        case 400: kind = .validation
        case 401: kind = .unauthorized
        case 403: kind = .forbidden
        case 404: kind = .notFound
        case 409: kind = .conflict
        case 429: kind = .rateLimited
        case 500...599: kind = .server
        default: kind = .unexpectedStatus
        }
        let retryAfter = response.headers["retry-after"].flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
        return APIError(kind: kind, status: response.status, payload: payload, retryAfter: retryAfter)
    }
}
