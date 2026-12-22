import Foundation

/// L'apparence choisie dans Réglages › Apparence. Gardée sur cet iPhone (pas sur le compte), d'une session
/// à l'autre. Le thème clair reste celui du premier lancement ; « Système » suit le réglage de l'iPhone.
public enum AppearancePreference: String, CaseIterable, Sendable {
    case light
    case dark
    case system

    /// La clé dans les préférences de l'app.
    public static let storageKey = "appearance"
    /// Au premier lancement : clair.
    public static let initial: AppearancePreference = .light

    /// Relit une valeur gardée ; une valeur absente ou inconnue redonne le thème initial.
    public init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? Self.initial
    }

    /// La clé du thème des widgets, dans les préférences partagées avec l'extension.
    public static let widgetStorageKey = "widgetAppearance"

    /// Le thème des widgets, réglé à part : au départ, il suit l'iPhone.
    public init(widgetStored stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .system
    }
}
