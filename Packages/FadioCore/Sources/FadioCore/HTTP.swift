import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HTTPMethod: String, Codable, Sendable {
    case get = "GET", post = "POST", patch = "PATCH", put = "PUT", delete = "DELETE"

    /// Les écritures portent une clé d'idempotence ; les lectures non.
    public var isWrite: Bool { self != .get }
}

/// Une requête vers l'API, relative à `/api/v2`. Elle est `Codable` pour que la file
/// hors ligne puisse l'enregistrer telle quelle et la rejouer plus tard.
public struct APIRequest: Codable, Equatable, Sendable {
    public var method: HTTPMethod
    /// Chemin relatif qui commence par `/` (ex. `/days/today`).
    public var path: String
    public var query: [String: String]
    public var body: Data?
    /// Une clé par geste de l'utilisateur, gardée tant que l'envoi n'a pas abouti.
    public var idempotencyKey: String?
    /// En-têtes en plus (ex. `If-None-Match` pour le catalogue d'exercices).
    public var headers: [String: String]

    public init(method: HTTPMethod, path: String, query: [String: String] = [:], body: Data? = nil,
                idempotencyKey: String? = nil, headers: [String: String] = [:]) {
        precondition(path.hasPrefix("/"), "Le chemin doit commencer par /")
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.idempotencyKey = idempotencyKey
        self.headers = headers
    }

    private enum CodingKeys: String, CodingKey {
        case method, path, query, body, idempotencyKey, headers
    }

    // Décodage tolérant : une file enregistrée par une version plus ancienne reste lisible.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        method = try c.decode(HTTPMethod.self, forKey: .method)
        path = try c.decode(String.self, forKey: .path)
        query = try c.decodeIfPresent([String: String].self, forKey: .query) ?? [:]
        body = try c.decodeIfPresent(Data.self, forKey: .body)
        idempotencyKey = try c.decodeIfPresent(String.self, forKey: .idempotencyKey)
        headers = try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
    }

    public static func get(_ path: String, query: [String: String] = [:], headers: [String: String] = [:]) -> APIRequest {
        APIRequest(method: .get, path: path, query: query, headers: headers)
    }

    /// Une écriture avec un corps JSON. Une clé d'idempotence est créée si on n'en donne pas.
    public static func write<Body: Encodable>(_ method: HTTPMethod, _ path: String, json: Body, idempotencyKey: String? = UUID().uuidString) throws -> APIRequest {
        APIRequest(method: method, path: path, body: try JSONCoding.encoder.encode(json), idempotencyKey: idempotencyKey)
    }

    /// Une écriture sans corps (ex. `DELETE /account`).
    public static func write(_ method: HTTPMethod, _ path: String, idempotencyKey: String? = UUID().uuidString) -> APIRequest {
        APIRequest(method: method, path: path, idempotencyKey: idempotencyKey)
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    /// En-têtes, noms en minuscules.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        self.body = body
    }
}

/// Ce qui envoie réellement une requête : `URLSession` dans l'app, un faux dans les tests.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                    return
                }
                var headers: [String: String] = [:]
                for (key, value) in http.allHeaderFields {
                    headers[String(describing: key)] = String(describing: value)
                }
                continuation.resume(returning: HTTPResponse(status: http.statusCode, headers: headers, body: data ?? Data()))
            }
            task.resume()
        }
    }
}

public enum JSONCoding {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static var decoder: JSONDecoder { JSONDecoder() }
}
