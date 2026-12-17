import Foundation

/// Routes du connecteur ChatGPT, sous l'alias `/api/v2/mcp` (chemins relatifs à `/api/v2`).
/// Le point d'entrée JSON-RPC et l'OAuth MCP ne sont pas pour l'app : ils servent ChatGPT.
public extension Endpoints {
    /// `GET /mcp/drafts?id=` → `ChatGPTDraft`.
    static func chatGPTDraft(id draftId: String) -> APIRequest {
        .get("/mcp/drafts", query: ["id": draftId])
    }

    /// Valide (ou refuse) un brouillon : il est alors enregistré.
    static func decideChatGPTDraft(_ decision: ChatGPTDraftDecision) throws -> APIRequest {
        try .write(.post, "/mcp/drafts", json: decision)
    }

    /// `GET /mcp/connections` → `LooseList<ChatGPTConnection>`.
    static func chatGPTConnections() -> APIRequest { .get("/mcp/connections") }

    /// Retire l'accès en écriture d'une connexion (`PATCH {id}`).
    static func removeChatGPTWriteAccess(connectionId: String) throws -> APIRequest {
        try .write(.patch, "/mcp/connections", json: ChatGPTConnectionIDBody(id: connectionId))
    }

    /// Révoque une connexion (`DELETE {id}`).
    static func revokeChatGPTConnection(connectionId: String) throws -> APIRequest {
        try .write(.delete, "/mcp/connections", json: ChatGPTConnectionIDBody(id: connectionId))
    }
}
