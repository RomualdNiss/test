import Foundation

/// Ce que l'app et l'extension des widgets partagent (compilé dans les deux cibles).
enum FadioShared {
    /// Le groupe d'apps : l'app y dépose l'instantané lu par les widgets.
    static let appGroup = "group.fr.pixelprestige.fadio"
    /// Le schéma des liens profonds (`fadio://…`).
    static let urlScheme = "fadio"
}
