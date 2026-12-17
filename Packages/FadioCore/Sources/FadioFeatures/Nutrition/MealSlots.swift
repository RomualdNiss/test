import Foundation

/// Les moments de repas et la devinette du moment selon l'heure.
public enum MealSlots {
    /// Les quatre moments classiques, quand les réglages n'en donnent pas.
    public static let defaultKeys = ["breakfast", "lunch", "dinner", "snack"]

    /// Le moment probable à cette heure locale (0–23), parmi les moments de l'utilisateur.
    /// Matin → petit-déjeuner, midi → déjeuner, après-midi → collation, soir → dîner, nuit → collation.
    public static func guess(hour: Int, slots: [MealSlot]) -> String {
        let keys = slots.isEmpty ? defaultKeys : slots.map(\.key)
        let preferred: [String]
        switch hour {
        case 4..<11: preferred = ["breakfast", "snack"]
        case 11..<15: preferred = ["lunch", "snack"]
        case 15..<18: preferred = ["snack", "lunch", "dinner"]
        case 18..<23: preferred = ["dinner", "snack"]
        default: preferred = ["snack", "dinner"]
        }
        return preferred.first(where: keys.contains) ?? keys.first ?? "snack"
    }

    /// Le moment effectif : celui demandé s'il existe chez l'utilisateur, sinon celui deviné.
    public static func resolve(requested: String?, hour: Int, slots: [MealSlot]) -> String {
        let keys = slots.isEmpty ? defaultKeys : slots.map(\.key)
        if let requested, keys.contains(requested) { return requested }
        return guess(hour: hour, slots: slots)
    }

    /// La clé de traduction d'un moment standard (`nutrition.slot.lunch`), nil pour un moment perso.
    public static func localizationKey(for key: String) -> String? {
        defaultKeys.contains(key) ? "nutrition.slot.\(key)" : nil
    }
}
