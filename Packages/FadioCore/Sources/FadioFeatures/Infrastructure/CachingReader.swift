import Foundation

/// Une valeur lue, et si elle vient du cache (réseau absent).
public struct Fresh<Value> {
    public let value: Value
    /// Vrai si la valeur vient du cache parce que le réseau a manqué.
    public let isStale: Bool
    public let fetchedAt: Date

    public init(value: Value, isStale: Bool, fetchedAt: Date) {
        self.value = value
        self.isStale = isStale
        self.fetchedAt = fetchedAt
    }
}

extension Fresh: Sendable where Value: Sendable {}
extension Fresh: Equatable where Value: Equatable {}

public protocol ResponseCaching: Sendable {
    func entry(for key: String) -> (data: Data, storedAt: Date)?
    func store(_ data: Data, for key: String, at date: Date)
    func removeAll()
}

/// Le cache des lectures, un fichier par requête, dans un dossier propre à l'utilisateur.
public final class FileResponseCache: ResponseCaching, @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    private func url(for key: String) -> URL {
        directory.appendingPathComponent(Self.fileName(for: key))
    }

    /// FNV-1a 64 bits : un nom de fichier court et stable (pas de CryptoKit sous Linux).
    static func fileName(for key: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16) + ".json"
    }

    public func entry(for key: String) -> (data: Data, storedAt: Date)? {
        lock.withLock {
            let url = url(for: key)
            guard let data = try? Data(contentsOf: url),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
            return (data, attributes[.modificationDate] as? Date ?? .distantPast)
        }
    }

    public func store(_ data: Data, for key: String, at date: Date) {
        lock.withLock {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = url(for: key)
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
    }

    public func removeAll() {
        lock.withLock { try? FileManager.default.removeItem(at: directory) }
    }
}

public final class MemoryResponseCache: ResponseCaching, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: (Data, Date)] = [:]

    public init() {}

    public func entry(for key: String) -> (data: Data, storedAt: Date)? {
        lock.withLock { entries[key].map { (data: $0.0, storedAt: $0.1) } }
    }

    public func store(_ data: Data, for key: String, at date: Date) {
        lock.withLock { entries[key] = (data, date) }
    }

    public func removeAll() {
        lock.withLock { entries.removeAll() }
    }
}

/// Lit l'API et garde chaque réponse : sans réseau, on rend la dernière valeur connue (`isStale`).
public struct CachingReader: Sendable {
    private let sender: any APISending
    private let cache: any ResponseCaching
    private let now: @Sendable () -> Date

    public init(sender: any APISending, cache: any ResponseCaching, now: @escaping @Sendable () -> Date = { Date() }) {
        self.sender = sender
        self.cache = cache
        self.now = now
    }

    static func cacheKey(for request: APIRequest) -> String {
        let query = request.query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        return "\(request.method.rawValue) \(request.path)?\(query)"
    }

    /// Lit, garde la réponse, et retombe sur le cache si le réseau manque (ou si le serveur est en panne).
    public func fetch<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) async throws -> Fresh<T> {
        let key = Self.cacheKey(for: request)
        do {
            let response = try await sender.send(request)
            let value = try Self.decode(T.self, from: response)
            if request.method == .get {
                cache.store(response.body, for: key, at: now())
            }
            return Fresh(value: value, isStale: false, fetchedAt: now())
        } catch let error as APIError where error.isTemporary {
            guard request.method == .get, let cached = cache.entry(for: key),
                  let value = try? JSONCoding.decoder.decode(T.self, from: cached.data) else { throw error }
            return Fresh(value: value, isStale: true, fetchedAt: cached.storedAt)
        }
    }

    /// La dernière valeur gardée, sans réseau (pour un premier affichage instantané).
    public func cached<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) -> Fresh<T>? {
        guard let entry = cache.entry(for: Self.cacheKey(for: request)),
              let value = try? JSONCoding.decoder.decode(T.self, from: entry.data) else { return nil }
        return Fresh(value: value, isStale: true, fetchedAt: entry.storedAt)
    }

    /// Lit sans cache (aperçu du plan, recherche…) : une erreur réseau est rendue telle quelle.
    public func fetchLive<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) async throws -> T {
        try Self.decode(T.self, from: try await sender.send(request))
    }

    /// Envoie sans passer par la file (suppression du compte, analyse IA, export…).
    public func sendLive(_ request: APIRequest) async throws -> HTTPResponse {
        try await sender.send(request)
    }

    /// Lit puis met à jour un état `Loadable` en gardant la valeur précédente en cas d'échec.
    public func load<T: Decodable>(_ request: APIRequest, previous: Loadable<T>, as type: T.Type = T.self) async -> Loadable<T> {
        do {
            let fresh: Fresh<T> = try await fetch(request)
            return .loaded(fresh.value, isStale: fresh.isStale)
        } catch let error as APIError {
            return .failed(error, previous: previous.value)
        } catch {
            return .failed(APIError(kind: .transport, detail: String(describing: error)), previous: previous.value)
        }
    }

    public func clear() { cache.removeAll() }

    private static func decode<T: Decodable>(_ type: T.Type, from response: HTTPResponse) throws -> T {
        do {
            return try JSONCoding.decoder.decode(T.self, from: response.body)
        } catch {
            throw APIError(kind: .decoding, status: response.status, detail: String(describing: error))
        }
    }
}
