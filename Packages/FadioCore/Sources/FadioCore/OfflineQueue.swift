import Foundation

/// Un identifiant créé sur l'iPhone pour un objet pas encore connu du serveur
/// (un repas logué hors ligne, par exemple). Les écritures suivantes peuvent le citer
/// dans leur chemin ou leur corps : la file le remplace par l'identifiant du serveur au rejeu.
public struct LocalID: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let prefix = "local-"
    public let rawValue: String

    public init() {
        rawValue = Self.prefix + UUID().uuidString.lowercased()
    }

    public init?(rawValue: String) {
        guard rawValue.hasPrefix(Self.prefix), UUID(uuidString: String(rawValue.dropFirst(Self.prefix.count))) != nil else { return nil }
        self.rawValue = rawValue
    }

    public var description: String { rawValue }

    /// Les identifiants locaux cités dans un texte.
    static func occurrences(in text: String) -> Set<LocalID> {
        var found = Set<LocalID>()
        var searchRange = text.startIndex..<text.endIndex
        while let range = text.range(of: prefix, range: searchRange) {
            let end = text.index(range.upperBound, offsetBy: 36, limitedBy: text.endIndex) ?? text.endIndex
            if let id = LocalID(rawValue: String(text[range.lowerBound..<end])) {
                found.insert(id)
            }
            searchRange = range.upperBound..<text.endIndex
        }
        return found
    }
}

/// Une écriture en attente d'envoi. Son `id` sert de clé d'idempotence : elle ne change
/// pas d'un essai à l'autre, donc un rejeu après une réponse perdue ne crée pas de doublon.
public struct PendingWrite: Codable, Equatable, Identifiable, Sendable {
    /// L'objet que cette écriture crée, et où lire son identifiant dans la réponse.
    public struct Produces: Codable, Equatable, Sendable {
        public let localID: LocalID
        /// Pointeur JSON (RFC 6901) vers l'identifiant dans la réponse, ex. `/meal/id`.
        public let jsonPointer: String

        public init(localID: LocalID, jsonPointer: String) {
            self.localID = localID
            self.jsonPointer = jsonPointer
        }
    }

    public let id: UUID
    public var request: APIRequest
    public let createdAt: Date
    public var attempts: Int
    public var produces: Produces?
    /// Texte court pour l'interface (« 250 ml d'eau »). Jamais envoyé.
    public var label: String?

    public init(id: UUID, request: APIRequest, createdAt: Date, attempts: Int = 0, produces: Produces? = nil, label: String? = nil) {
        self.id = id
        self.request = request
        self.createdAt = createdAt
        self.attempts = attempts
        self.produces = produces
        self.label = label
    }
}

public struct FailedWrite: Codable, Equatable, Identifiable, Sendable {
    public enum Reason: String, Codable, Sendable {
        /// Le serveur a refusé (400, 403, 404…).
        case rejected
        /// 409 : le serveur a une version plus récente.
        case conflict
        /// Elle dépendait d'un objet dont la création a échoué.
        case dependencyFailed
    }

    public var write: PendingWrite
    public var reason: Reason
    public var status: Int?
    public var code: String?
    public var message: String?
    public var requestId: String?
    public var failedAt: Date

    public var id: UUID { write.id }

    /// Supprimer ce qui n'existe plus (404), ou n'a jamais été créé, a déjà le résultat voulu.
    var isAlreadyDone: Bool {
        write.request.method == .delete && (reason == .dependencyFailed || status == 404)
    }
}

/// Ce que la file garde sur disque.
public struct QueueState: Codable, Equatable, Sendable {
    /// Un identifiant du serveur, avec son type JSON (le corps doit garder `812` et `"uuid"`).
    public struct ServerID: Codable, Equatable, Sendable {
        public let value: String
        public let isNumber: Bool

        var jsonFragment: String {
            if isNumber { return value }
            let data = (try? JSONEncoder().encode([value])) ?? Data("[\"\"]".utf8)
            return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
        }
    }

    public var pending: [PendingWrite] = []
    public var failed: [FailedWrite] = []
    public var resolved: [String: ServerID] = [:]
    public var deadLocalIDs: Set<String> = []

    public init() {}
}

public protocol QueueStore: Sendable {
    func load() throws -> QueueState?
    func save(_ state: QueueState) throws
}

/// La file enregistrée dans un fichier JSON, réécrit en entier à chaque changement (écriture atomique).
public struct FileQueueStore: QueueStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() throws -> QueueState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(QueueState.self, from: Data(contentsOf: url))
    }

    public func save(_ state: QueueState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}

public final class MemoryQueueStore: QueueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var state: QueueState?

    public init(_ state: QueueState? = nil) {
        self.state = state
    }

    public func load() throws -> QueueState? { lock.withLock { state } }
    public func save(_ state: QueueState) throws { lock.withLock { self.state = state } }
}

public enum FlushOutcome: Equatable, Sendable {
    /// Tout est parti (ou mis de côté parmi les échecs).
    case drained
    /// Pas de réseau : on réessaiera au retour du réseau.
    case offline
    /// 429 : attendre avant de réessayer.
    case rateLimited(retryAfter: TimeInterval?)
    /// 5xx : le serveur est en panne.
    case serverUnavailable
    /// Plus de session : il faut se reconnecter, rien n'est perdu.
    case signedOut
    /// Un vidage est déjà en cours.
    case alreadyRunning
}

/// La file d'écritures hors ligne : chaque geste y entre, puis part dans l'ordre dès que possible.
///
/// - Un échec temporaire (réseau, 429, 5xx) **arrête** le vidage : l'ordre est gardé.
/// - Un refus (4xx) met l'écriture de côté parmi les échecs, et la suite continue.
/// - Une écriture qui dépend d'un objet dont la création a échoué est mise de côté elle aussi.
public actor OfflineQueue {
    private var state: QueueState
    private let store: QueueStore
    private let sender: APISending
    private var isFlushing = false
    private let now: @Sendable () -> Date

    public init(store: QueueStore, sender: APISending, now: @escaping @Sendable () -> Date = { Date() }) throws {
        self.store = store
        self.sender = sender
        self.now = now
        var state = try store.load() ?? QueueState()
        // Une version précédente gardait ces suppressions sans objet : elles n'ont rien à demander à personne.
        state.failed.removeAll(where: \.isAlreadyDone)
        self.state = state
    }

    public var pending: [PendingWrite] { state.pending }
    public var failed: [FailedWrite] { state.failed }

    /// L'identifiant du serveur pour un identifiant local, s'il est déjà connu.
    public func serverID(for localID: LocalID) -> String? {
        state.resolved[localID.rawValue]?.value
    }

    /// Ajoute un geste à la file et l'enregistre sur disque avant de rendre la main.
    @discardableResult
    public func enqueue(_ request: APIRequest, label: String? = nil, produces: PendingWrite.Produces? = nil) throws -> PendingWrite {
        guard !request.isPublicReport else { throw APIError(kind: .validation) }
        let id = UUID()
        var request = request
        request.idempotencyKey = id.uuidString
        let write = PendingWrite(id: id, request: request, createdAt: now(), attempts: 0, produces: produces, label: label)
        state.pending.append(write)
        do {
            try store.save(state)
        } catch {
            state.pending.removeAll { $0.id == id }
            throw error
        }
        return write
    }

    /// Envoie les écritures en attente, dans l'ordre, jusqu'au premier échec temporaire.
    public func flush() async -> FlushOutcome {
        guard !isFlushing else { return .alreadyRunning }
        isFlushing = true
        defer { isFlushing = false }

        while let write = state.pending.first {
            let referenced = LocalID.occurrences(in: write.request.path)
                .union(write.request.body.map { LocalID.occurrences(in: String(decoding: $0, as: UTF8.self)) } ?? [])
            let unresolvable = referenced.filter { state.resolved[$0.rawValue] == nil }
            if !unresolvable.isEmpty {
                // Le seul cas : l'objet cité n'a jamais été créé (création refusée ou réponse illisible).
                moveToFailed(write, reason: .dependencyFailed, error: nil)
                continue
            }

            do {
                let request = substitute(write.request)
                let response = try await sender.send(request)
                state.pending.removeAll { $0.id == write.id }
                if let produces = write.produces {
                    if let serverID = Self.createdID(produces.jsonPointer, request: request, response: response.body) {
                        state.resolved[produces.localID.rawValue] = serverID
                    } else {
                        state.deadLocalIDs.insert(produces.localID.rawValue)
                    }
                }
                persist()
            } catch {
                let apiError = error as? APIError ?? APIError(kind: .transport, detail: String(describing: error))
                switch apiError.kind {
                case .transport:
                    bumpAttempts(write.id)
                    return .offline
                case .rateLimited:
                    bumpAttempts(write.id)
                    return .rateLimited(retryAfter: apiError.retryAfter)
                case .server:
                    bumpAttempts(write.id)
                    return .serverUnavailable
                case .notSignedIn, .unauthorized:
                    return .signedOut
                case .conflict:
                    moveToFailed(write, reason: .conflict, error: apiError)
                case .validation, .forbidden, .notFound, .unexpectedStatus, .decoding:
                    moveToFailed(write, reason: .rejected, error: apiError)
                }
            }
        }
        return .drained
    }

    /// Remet un échec à la fin de la file (après une correction, par exemple).
    public func retryFailed(_ id: UUID) {
        guard let index = state.failed.firstIndex(where: { $0.id == id }) else { return }
        var write = state.failed.remove(at: index).write
        write.attempts = 0
        if let produces = write.produces {
            state.deadLocalIDs.remove(produces.localID.rawValue)
        }
        state.pending.append(write)
        persist()
    }

    /// Abandonne un échec : l'utilisateur l'a vu et n'en veut plus.
    public func discardFailed(_ id: UUID) {
        state.failed.removeAll { $0.id == id }
        persist()
    }

    // MARK: Privé

    private func moveToFailed(_ write: PendingWrite, reason: FailedWrite.Reason, error: APIError?) {
        state.pending.removeAll { $0.id == write.id }
        if let produces = write.produces {
            state.deadLocalIDs.insert(produces.localID.rawValue)
        }
        let failure = FailedWrite(
            write: write,
            reason: reason,
            status: error?.status,
            code: error?.payload?.code ?? error?.payload?.error,
            message: error?.payload?.message,
            requestId: error?.requestId,
            failedAt: now()
        )
        if !failure.isAlreadyDone { state.failed.append(failure) }
        persist()
    }

    private func bumpAttempts(_ id: UUID) {
        guard let index = state.pending.firstIndex(where: { $0.id == id }) else { return }
        state.pending[index].attempts += 1
        persist()
    }

    private func persist() {
        // En cas d'échec d'écriture, l'état en mémoire reste juste ; on réessaiera au prochain changement.
        try? store.save(state)
    }

    private func substitute(_ request: APIRequest) -> APIRequest {
        var request = request
        for (local, server) in state.resolved {
            if request.path.contains(local) {
                request.path = request.path.replacingOccurrences(of: local, with: server.value)
            }
            if let body = request.body {
                let text = String(decoding: body, as: UTF8.self)
                if text.contains(local) {
                    request.body = Data(text.replacingOccurrences(of: "\"\(local)\"", with: server.jsonFragment).utf8)
                }
            }
        }
        return request
    }

    /// FitTrack renvoie parfois le parent complet. On utilise le parent déjà résolu
    /// et l'indice envoyé, jamais la position dans le tableau ni le dernier élément.
    static func createdID(_ pointer: String, request: APIRequest, response: Data) -> QueueState.ServerID? {
        if let direct = extract(pointer, from: response) { return direct }
        typealias Row = [String: Any]
        guard request.method == .post, let body = request.body,
              let input = try? JSONSerialization.jsonObject(with: body) as? Row,
              let root = try? JSONSerialization.jsonObject(with: response) as? Row else { return nil }
        let parts = request.path.split(separator: "/").map(String.init)
        guard parts.first == "workouts", parts.count >= 4 else { return nil }
        func unique(_ rows: Any?, _ key: String, _ value: Any?) -> Row? {
            guard let value, let rows = rows as? [Row] else { return nil }
            let matches = rows.filter { row in
                guard let actual = row[key] else { return false }
                return String(describing: actual) == String(describing: value)
            }
            return matches.count == 1 ? matches.first : nil
        }
        let days = (root["routine"] as? Row)?["days"]
        let exercises = (root["session"] as? Row)?["exercises"]
        let parent = parts[parts.count - 2]
        let row: Row?
        switch (pointer, parts.last) {
        case (WorkoutResponsePointers.routineDay, "days"):
            row = unique(days, "dayIndex", input["dayIndex"])
        case (WorkoutResponsePointers.sessionExercise, "exercises"):
            let items = parts[1] == "routines" ? unique(days, "id", parent)?["exercises"] : exercises
            row = unique(items, "orderIndex", input["orderIndex"])
        case (WorkoutResponsePointers.set, "sets"):
            let sets = unique(exercises, "id", parent)?["sets"]
            row = unique(sets, "setIndex", input["setIndex"])
        default: return nil
        }
        guard let row, let data = try? JSONSerialization.data(withJSONObject: row) else { return nil }
        return extract("/id", from: data)
    }

    static func extract(_ pointer: String, from body: Data) -> QueueState.ServerID? {
        guard var node = try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed]) else { return nil }
        let tokens = pointer.split(separator: "/", omittingEmptySubsequences: true).map {
            $0.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
        }
        for token in tokens {
            if let object = node as? [String: Any], let next = object[token] {
                node = next
            } else if let array = node as? [Any], let index = Int(token), array.indices.contains(index) {
                node = array[index]
            } else {
                return nil
            }
        }
        if let string = node as? String { return .init(value: string, isNumber: false) }
        if let int = node as? Int { return .init(value: String(int), isNumber: true) }
        if let double = node as? Double { return .init(value: String(double), isNumber: true) }
        return nil
    }
}
