import Foundation

// Le jeûne intermittent côté serveur : `GET /fasting` et `PUT /fasting/sessions/:id`.

/// Un jeûne tel que le serveur le garde (dates ISO 8601). `endedAt` absent : en cours.
public struct FastingRecord: Decodable, Equatable, Sendable {
    public var id: String
    public var plan: String
    public var startedAt: String
    public var endedAt: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id"), let plan = c.loose(String.self, "plan"),
              let startedAt = c.loose(String.self, "startedAt") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Jeûne incomplet"))
        }
        self.id = id.rawValue
        self.plan = plan
        self.startedAt = startedAt
        endedAt = c.loose(String.self, "endedAt")
    }
}

/// Mes derniers jeûnes. `isConfigured` faux : le serveur ne sait pas encore les garder.
public struct FastingResponse: Decodable, Equatable, Sendable {
    public var isConfigured: Bool
    public var sessions: [FastingRecord]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        isConfigured = c.loose(Bool.self, "configured") ?? false
        sessions = (c.loose([LossyElement<FastingRecord>].self, "sessions") ?? []).compactMap(\.value)
    }
}

/// Un jeûne à enregistrer. Sans `endedAt` : en cours.
public struct FastingInput: Encodable, Sendable {
    public var plan: String
    public var startedAt: String
    public var endedAt: String?

    public init(plan: String, startedAt: String, endedAt: String? = nil) {
        self.plan = plan
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

public extension Endpoints {
    static func fasting() -> APIRequest { .get("/fasting") }

    /// Rejouable : l'identifiant vient de l'app.
    static func saveFasting(id: UUID, _ input: FastingInput) throws -> APIRequest {
        try .write(.put, "/fasting/sessions/\(id.uuidString.lowercased())", json: input)
    }
}
