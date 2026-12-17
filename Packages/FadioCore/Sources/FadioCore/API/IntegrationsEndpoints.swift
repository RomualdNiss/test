import Foundation

public extension Endpoints {
    /// `GET /integrations` → `IntegrationsStatus`.
    static func integrations() -> APIRequest { .get("/integrations") }

    /// → `IntegrationConnectResult` (ouvrir `authUrl` s'il y en a une).
    static func connectIntegration(_ provider: IntegrationProvider) -> APIRequest {
        .write(.post, "/integrations/\(provider.rawValue)/connect")
    }

    static func disconnectIntegration(_ provider: IntegrationProvider) -> APIRequest {
        .write(.post, "/integrations/\(provider.rawValue)/disconnect")
    }

    /// Idempotente : la clé est gardée par la file en cas de rejeu.
    static func syncIntegration(_ provider: IntegrationProvider) -> APIRequest {
        .write(.post, "/integrations/\(provider.rawValue)/sync")
    }

    /// → `BridgeTokenResult` (jeton affiché une seule fois).
    static func createAppleHealthBridgeToken() -> APIRequest {
        .write(.post, "/integrations/apple-health/bridge-token")
    }

    static func revokeAppleHealthBridgeToken() -> APIRequest {
        .write(.delete, "/integrations/apple-health/bridge-token")
    }

    /// Envoie des journées Apple Santé avec le jeton utilisateur (l'app n'a pas besoin du jeton du pont).
    /// Idempotente → `HealthIngestResult`.
    static func ingestAppleHealth(_ payload: HealthIngestPayload) throws -> APIRequest {
        try .write(.post, "/integrations/apple-health/ingest", json: payload)
    }
}
