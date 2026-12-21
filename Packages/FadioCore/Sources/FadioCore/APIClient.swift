import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Donne le jeton d'accès Supabase. L'app le branche sur `supabase-swift`.
public protocol AccessTokenProvider: Sendable {
    /// Le jeton courant, ou `nil` si personne n'est connecté.
    func accessToken() async -> String?
    /// Force un rafraîchissement de la session ; `nil` si elle n'est plus valable.
    func refreshedAccessToken() async -> String?
}

/// Ce qu'on sait envoyer : le client réel, ou un faux dans les tests de la file.
public protocol APISending: Sendable {
    func send(_ request: APIRequest) async throws -> HTTPResponse
}

/// Ce qu'on sait lire et décoder : le client réel, ou un faux dans les tests des écrans.
public protocol APIReading: Sendable {
    func send<T: Decodable>(_ request: APIRequest, as type: T.Type) async throws -> T
}

public extension APIReading {
    func send<T: Decodable>(_ request: APIRequest) async throws -> T {
        try await send(request, as: T.self)
    }
}

/// Le client unique de l'API FitTrack.
///
/// - ajoute `Authorization: Bearer …` sauf pour les rapports publics ;
/// - sur 401, rafraîchit la session et rejoue **une** fois ;
/// - ajoute `Idempotency-Key` aux écritures ;
/// - transforme toute réponse non 2xx en `APIError` (avec `fieldErrors`, `requestId`, `Retry-After`).
public final class APIClient: APISending, APIReading {
    public let baseURL: URL
    private let transport: HTTPTransport
    private let tokens: AccessTokenProvider
    private let userAgent: String

    public init(baseURL: URL, transport: HTTPTransport = URLSessionTransport(), tokens: AccessTokenProvider, userAgent: String = "Fadio-iOS") {
        self.baseURL = baseURL
        self.transport = transport
        self.tokens = tokens
        self.userAgent = userAgent
    }

    public func send(_ request: APIRequest) async throws -> HTTPResponse {
        let token = request.isPublicReport ? nil : await tokens.accessToken()
        guard request.isPublicReport || token != nil else {
            throw APIError(kind: .notSignedIn)
        }
        var response = try await perform(request, token: token)
        if response.status == 401 && !request.isPublicReport {
            guard let fresh = await tokens.refreshedAccessToken() else {
                throw APIError.from(response: response)
            }
            response = try await perform(request, token: fresh)
        }
        // 304 : rien n'a changé depuis l'ETag envoyé ; ce n'est pas une erreur.
        guard (200..<300).contains(response.status) || response.status == 304 else {
            throw APIError.from(response: response)
        }
        return response
    }

    /// Envoie et décode la réponse.
    public func send<T: Decodable>(_ request: APIRequest, as type: T.Type) async throws -> T {
        let response = try await send(request)
        do {
            return try JSONCoding.decoder.decode(T.self, from: response.body)
        } catch {
            throw APIError(kind: .decoding, status: response.status, detail: String(describing: error))
        }
    }

    func urlRequest(for request: APIRequest, token: String?) throws -> URLRequest {
        guard var components = URLComponents(string: baseURL.absoluteString + request.path) else {
            throw APIError(kind: .unexpectedStatus, detail: "URL invalide : \(request.path)")
        }
        if !request.query.isEmpty {
            components.queryItems = request.query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw APIError(kind: .unexpectedStatus, detail: "URL invalide : \(request.path)")
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.timeoutInterval = 30
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        // Le connecteur exige l’origine du service pour les mutations de gestion.
        if request.method.isWrite && ["/mcp/drafts", "/mcp/connections"].contains(request.path),
           var origin = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) {
            origin.path = ""
            origin.query = nil
            origin.fragment = nil
            urlRequest.setValue(origin.string, forHTTPHeaderField: "Origin")
        }
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        if request.isPublicReport {
            urlRequest.setValue(nil, forHTTPHeaderField: "Authorization")
            urlRequest.setValue(nil, forHTTPHeaderField: "Idempotency-Key")
        } else if request.method.isWrite, let key = request.idempotencyKey {
            urlRequest.setValue(key, forHTTPHeaderField: "Idempotency-Key")
        }
        return urlRequest
    }

    private func perform(_ request: APIRequest, token: String?) async throws -> HTTPResponse {
        let urlRequest = try urlRequest(for: request, token: token)
        do {
            return try await transport.send(urlRequest)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError(kind: .transport, detail: String(describing: error))
        }
    }
}
