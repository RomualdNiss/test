import Foundation

/// Le résultat d'un enregistrement fait en ligne (formulaires de réglages) : les erreurs de champ du serveur
/// sont gardées par nom de champ, pour être montrées sous le bon contrôle.
public struct ServerFormErrors: Equatable, Sendable {
    /// Champ → raison brute du serveur (`too_long`, `invalid`…). La vue montre un texte traduit générique.
    public private(set) var byField: [String: String] = [:]
    /// L'erreur globale (réseau, serveur…), si l'enregistrement a échoué.
    public private(set) var error: APIError?

    public init() {}

    public init(_ error: APIError) {
        self.error = error
        for item in error.payload?.fieldErrors ?? [] where byField[item.field] == nil {
            byField[item.field] = item.reason
        }
    }

    public var isEmpty: Bool { error == nil && byField.isEmpty }

    public func has(_ field: String) -> Bool { byField[field] != nil }
}

extension Error {
    /// Toute erreur, ramenée à une `APIError` (une erreur inconnue compte comme une panne réseau).
    var settingsAPIError: APIError {
        (self as? APIError) ?? APIError(kind: .transport, detail: String(describing: self))
    }
}

extension Double {
    /// Égalité à une décimale près : ce que l'utilisateur voit dans un formulaire.
    func settingsRoughlyEquals(_ other: Double?) -> Bool {
        guard let other else { return false }
        return abs(self - other) < 0.05
    }
}
