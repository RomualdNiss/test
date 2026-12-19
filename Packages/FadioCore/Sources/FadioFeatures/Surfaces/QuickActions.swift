import Foundation

/// Les actions rapides de l'icône (appui long sur l'écran d'accueil).
public enum QuickAction: String, CaseIterable, Sendable {
    case water
    case meal
    case workout
    case camera

    /// Le `type` d'un `UIApplicationShortcutItem`.
    public var type: String { "fr.pixelprestige.fadio.test.quick." + rawValue }

    public init?(type: String) {
        let prefix = "fr.pixelprestige.fadio.test.quick."
        guard type.hasPrefix(prefix) else { return nil }
        self.init(rawValue: String(type.dropFirst(prefix.count)))
    }

    /// Où mène l'action. La séance démarre ou reprend celle en cours.
    public var link: DeepLink {
        switch self {
        case .water: return .water(milliliters: nil)
        case .meal: return .meal(slotKey: nil, query: nil)
        case .workout: return .startWorkout
        case .camera: return .camera(.auto)
        }
    }

    /// Clé du titre (catalogue de textes), selon qu'une séance est en cours.
    public func titleKey(hasLiveWorkout: Bool) -> String {
        switch self {
        case .water: return "surfaces.quick.water"
        case .meal: return "surfaces.quick.meal"
        case .workout: return hasLiveWorkout ? "surfaces.quick.workout.resume" : "surfaces.quick.workout.start"
        case .camera: return "surfaces.quick.camera"
        }
    }

    /// Clé du sous-titre : où mène l'action dans la nouvelle navigation (onglets Aujourd'hui, Entraînement, Nutrition).
    public func subtitleKey(hasLiveWorkout: Bool) -> String {
        switch self {
        case .water: return "surfaces.quick.water.subtitle"
        case .meal: return "surfaces.quick.meal.subtitle"
        case .workout: return hasLiveWorkout ? "surfaces.quick.workout.resume.subtitle" : "surfaces.quick.workout.start.subtitle"
        case .camera: return "surfaces.quick.camera.subtitle"
        }
    }

    /// Nom du symbole SF.
    public var symbolName: String {
        switch self {
        case .water: return "drop.fill"
        case .meal: return "fork.knife"
        case .workout: return "dumbbell.fill"
        case .camera: return "camera.viewfinder"
        }
    }

    /// L'ordre affiché : la séance en tête quand elle est en cours.
    public static func ordered(hasLiveWorkout: Bool) -> [QuickAction] {
        hasLiveWorkout ? [.workout, .water, .meal, .camera] : [.water, .meal, .camera, .workout]
    }
}
