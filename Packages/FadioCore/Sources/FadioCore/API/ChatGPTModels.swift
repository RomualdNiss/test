import Foundation

public enum ChatGPTDraftKind: String, Codable, CaseIterable, Sendable {
    case workout, routine
}

/// Un brouillon préparé par ChatGPT, à relire puis valider dans l'app.
public struct ChatGPTDraft: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `workout` ou `routine` (texte brut : un type inconnu reste lisible).
    public var kind: String?
    /// Empreinte du contenu : renvoyée telle quelle à la validation, elle garantit qu'on valide ce qu'on a lu.
    public var fingerprint: String?
    public var payload: JSONValue?
    public var expectedUserId: String?
    public var createdAt: String?
    public var expiresAt: String?
    public var status: String?

    public init(from decoder: Decoder) throws {
        let outer = try decoder.container(keyedBy: LooseKey.self)
        // `{ draft: {…} }` ou le brouillon directement.
        if outer.contains(LooseKey("draft")), let nested = try? outer.decode(ChatGPTDraft.self, forKey: LooseKey("draft")) {
            self = nested
            return
        }
        guard let id = outer.looseID("id", "draftId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Brouillon sans id"))
        }
        self.id = id.rawValue
        kind = outer.loose(String.self, "kind", "type")
        fingerprint = outer.loose(String.self, "fingerprint")
        payload = outer.loose(JSONValue.self, "payload", "data", "content")
        expectedUserId = outer.looseID("expectedUserId", "userId", "user_id")?.rawValue
        createdAt = outer.loose(String.self, "createdAt", "created_at")
        expiresAt = outer.loose(String.self, "expiresAt", "expires_at")
        status = outer.loose(String.self, "status")
    }

    public var kindValue: ChatGPTDraftKind? { kind.flatMap(ChatGPTDraftKind.init(rawValue:)) }

    /// Le brouillon est-il pour ce compte ? Sinon, l'app refuse de le valider.
    public func belongs(to userId: String?) -> Bool {
        guard let expectedUserId else { return true }
        return expectedUserId.lowercased() == userId?.lowercased()
    }
}

/// Corps de `POST /mcp/drafts` : `{"id","fingerprint","approved","expectedUserId"}`.
public struct ChatGPTDraftDecision: Encodable, Equatable, Sendable {
    public var id: String
    public var fingerprint: String
    public var approved: Bool
    public var expectedUserId: String?

    public init(id: String, fingerprint: String, approved: Bool, expectedUserId: String?) {
        self.id = id
        self.fingerprint = fingerprint
        self.approved = approved
        self.expectedUserId = expectedUserId
    }

    public init?(draft: ChatGPTDraft, approved: Bool) {
        guard let fingerprint = draft.fingerprint else { return nil }
        self.init(id: draft.id, fingerprint: fingerprint, approved: approved, expectedUserId: draft.expectedUserId)
    }
}

/// Une connexion ChatGPT active (forme non documentée).
public struct ChatGPTConnection: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var clientName: String?
    public var scopes: [String]
    public var canWrite: Bool?
    public var createdAt: String?
    public var lastUsedAt: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "connectionId", "clientId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Connexion sans id"))
        }
        self.id = id.rawValue
        clientName = c.loose(String.self, "clientName", "name", "client")
        if let list = c.loose([String].self, "scopes") {
            scopes = list
        } else {
            scopes = (c.loose(String.self, "scope", "scopes") ?? "").split(separator: " ").map(String.init)
        }
        canWrite = c.loose(Bool.self, "canWrite", "writeAccess", "write") ?? (scopes.isEmpty ? nil : scopes.contains { $0.contains("write") })
        createdAt = c.loose(String.self, "createdAt", "connectedAt")
        lastUsedAt = c.loose(String.self, "lastUsedAt", "lastSeenAt")
    }
}

struct ChatGPTConnectionIDBody: Encodable, Equatable {
    let id: String
}
