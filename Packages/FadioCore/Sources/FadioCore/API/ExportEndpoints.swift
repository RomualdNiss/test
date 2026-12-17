import Foundation

public extension Endpoints {
    /// `GET /export` ou `/export-full` : la réponse est un fichier JSON brut, que la vue enregistre
    /// tel quel (utiliser `send(_:) -> HTTPResponse`, pas le décodage).
    static func export(_ kind: ExportKind) -> APIRequest { .get(kind.path) }

    /// Vérifie un fichier sans rien écrire → `ImportResult`. Le fichier est envoyé tel quel.
    static func validateImport(file: Data) -> APIRequest {
        rawJSON(.post, "/import/validate", file, idempotencyKey: nil)
    }

    /// Importe des journées (`{"entries":[…],"replace":false}`) → `ImportResult`. Idempotente.
    static func importJournal(file: Data, idempotencyKey: String = UUID().uuidString) -> APIRequest {
        rawJSON(.post, "/import", file, idempotencyKey: idempotencyKey)
    }

    /// Restaure une sauvegarde complète issue de `/export-full` → `ImportResult`. Idempotente.
    static func importFull(file: Data, idempotencyKey: String = UUID().uuidString) -> APIRequest {
        rawJSON(.post, "/import-full", file, idempotencyKey: idempotencyKey)
    }

    /// Charge des données d'exemple (démonstration) → `ImportResult`.
    static func loadSample() -> APIRequest {
        .write(.post, "/load-sample")
    }

    private static func rawJSON(_ method: HTTPMethod, _ path: String, _ body: Data, idempotencyKey: String?) -> APIRequest {
        APIRequest(method: method, path: path, body: body, idempotencyKey: idempotencyKey)
    }
}
