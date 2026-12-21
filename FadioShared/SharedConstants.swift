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
    }

    /// Le dossier partagé, ou nil (app non signée : simulateur de CI, aperçus).
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }
}
