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
public enum JSONValue: Codable, Equatable, Sendable {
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

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .bool(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        case .null: try c.encodeNil()
        }
    }

    /// N'importe quelle valeur encodable, en JSON libre.
    public static func from<T: Encodable>(_ value: T) -> JSONValue? {
        guard let data = try? JSONCoding.encoder.encode(value) else { return nil }
        return try? JSONCoding.decoder.decode(JSONValue.self, from: data)
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let map) = self { return map[key] }
        return nil
    }

    public var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}
