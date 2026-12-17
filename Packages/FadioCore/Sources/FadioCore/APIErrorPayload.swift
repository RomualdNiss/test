import Foundation

/// Le corps d'une réponse d'erreur de l'API : `{ error, code, message, fieldErrors, requestId }`.
public struct APIErrorPayload: Decodable, Equatable, Sendable {
    public struct FieldError: Decodable, Equatable, Sendable {
        public let field: String
        public let reason: String
        public let value: JSONValue?
        public let expected: String?
    }

    public let error: String
    public let code: String?
    public let message: String?
    public let fieldErrors: [FieldError]
    /// À garder dans les journaux : il retrouve la requête côté serveur.
    public let requestId: String?

    private enum CodingKeys: String, CodingKey {
        case error, code, message, fieldErrors, requestId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        error = try c.decode(String.self, forKey: .error)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        fieldErrors = try c.decodeIfPresent([FieldError].self, forKey: .fieldErrors) ?? []
        requestId = try c.decodeIfPresent(String.self, forKey: .requestId)
    }

    /// Les erreurs d'un champ donné (pour les afficher sous le bon contrôle).
    public func errors(for field: String) -> [FieldError] {
        fieldErrors.filter { $0.field == field }
    }
}

/// Une valeur JSON quelconque (la `value` d'une erreur de champ peut être de n'importe quel type).
public enum JSONValue: Decodable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }
}
