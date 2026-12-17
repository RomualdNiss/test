import Foundation

/// Un faux serveur pour les aperçus SwiftUI et les tests : des réponses par « MÉTHODE /chemin ».
/// Une requête inconnue échoue comme sans réseau, ce qui montre l'état hors ligne.
public final class StubSender: APISending, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: HTTPResponse]
    private var log: [APIRequest] = []

    public init(_ responses: [String: HTTPResponse] = [:]) {
        self.responses = responses
    }

    /// Enregistre un corps JSON (texte) pour « MÉTHODE /chemin ».
    public func respond(_ key: String, status: Int = 200, json: String) {
        lock.withLock { responses[key] = HTTPResponse(status: status, headers: [:], body: Data(json.utf8)) }
    }

    /// Enregistre une valeur encodée en JSON pour « MÉTHODE /chemin ».
    public func respond<T: Encodable>(_ key: String, status: Int = 200, value: T) {
        let body = (try? JSONCoding.encoder.encode(value)) ?? Data()
        lock.withLock { responses[key] = HTTPResponse(status: status, headers: [:], body: body) }
    }

    public var requests: [APIRequest] { lock.withLock { log } }

    public func send(_ request: APIRequest) async throws -> HTTPResponse {
        let key = "\(request.method.rawValue) \(request.path)"
        let response: HTTPResponse? = lock.withLock {
            log.append(request)
            return responses[key]
        }
        guard let response else { throw APIError(kind: .transport, detail: "stub: \(key)") }
        if (200..<300).contains(response.status) || response.status == 304 { return response }
        throw APIError.from(response: response)
    }
}

public extension FadioContext {
    /// Un contexte sans serveur : lectures depuis `sender`, écritures enregistrées.
    static func stub(_ sender: StubSender = StubSender(), writer: any WriteQueueing = RecordingWriter(),
                     now: @escaping @Sendable () -> Date = { Date() },
                     timeZone: TimeZone = TimeZone(identifier: "Europe/Paris") ?? .current) -> FadioContext {
        FadioContext(reader: CachingReader(sender: sender, cache: MemoryResponseCache(), now: now),
                     writer: writer, now: now, timeZone: { timeZone })
    }
}
