import Foundation

/// Ce que l'app et l'extension des widgets partagent (compilé dans les deux cibles).
enum FadioShared {
    /// Le groupe d'apps : l'app y dépose l'instantané lu par les widgets.
    static let appGroup = ["group", "fr", "pixelprestige", "fadio", "test"].joined(separator: ".")
    /// Le schéma des liens profonds (`fadiotest://…`).
    static let urlScheme = "fadiotest"
    /// Les identifiants (`kind`) des widgets, pour recharger un widget précis.
    enum WidgetKind {
        static let today = "today"
        static let lockScreen = "lockscreen"
        static let water = "water"
        static let workout = "workout"
        static let calories = "calories"
        static let macros = "macros"
        static let meals = "meals"
        static let fasting = "fasting"
        static let weight = "weight"
        static let week = "week"
    }

    /// Les préférences lues par l'app et par les widgets (le thème des widgets).
    static let defaults = UserDefaults(suiteName: appGroup)

    /// Le dossier partagé, ou nil (app non signée : simulateur de CI, aperçus).
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }
}
