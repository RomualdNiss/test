import Foundation

/// Les routes de l'API. Chaque domaine ajoute les siennes dans une `extension Endpoints`
/// (`API/<Domaine>Endpoints.swift`). Les écritures reçoivent une clé d'idempotence
/// (la file hors ligne la remplace par la sienne).
public enum Endpoints {
    /// Supprime définitivement le compte du porteur du jeton.
    public static func deleteAccount() -> APIRequest { .write(.delete, "/account") }
}
