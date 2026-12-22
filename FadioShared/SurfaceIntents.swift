import AppIntents
import Foundation
import FadioFeatures

// Intents partagés par l'app et l'extension des widgets (fichier compilé dans les deux cibles).
// Ils sont `LiveActivityIntent` : iOS les exécute dans le processus de l'app, qui seule a la session
// et la file d'écritures. L'app branche ses actions dans `SurfaceIntentBridge` au lancement.

/// Le pont entre les intents (compilés aussi dans l'extension) et l'app.
@MainActor
enum SurfaceIntentBridge {
    /// Ajoute de l'eau (ml) via la file d'écritures de l'app.
    static var logWater: ((Int) async throws -> Void)?
    /// Prépare la séance en direct (app lancée en arrière-plan par un bouton de la Live Activity).
    static var prepareWorkout: (() async -> Void)?
    /// Ouvre une destination ; tant que l'app n'a pas branché son routeur, les liens attendent ici.
    static var openHandler: ((DeepLink) -> Void)? {
        didSet {
            guard let openHandler else { return }
            let waiting = pendingLinks
            pendingLinks.removeAll()
            waiting.forEach(openHandler)
        }
    }

    private static var pendingLinks: [DeepLink] = []

    static func open(_ link: DeepLink) {
        if let openHandler {
            openHandler(link)
        } else {
            pendingLinks.append(link)
        }
    }
}

/// Les erreurs montrées par Siri, Raccourcis ou le widget.
enum SurfaceIntentError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    case unavailable
    case invalidAmount
    case invalidWeight

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: return "surfaces.intent.error.signedOut"
        case .unavailable: return "surfaces.intent.error.unavailable"
        case .invalidAmount: return "surfaces.intent.error.invalidAmount"
        case .invalidWeight: return "surfaces.intent.error.invalidWeight"
        }
    }
}

/// Ajoute de l'eau à la journée (Siri, Raccourcis, bouton du widget, Centre de contrôle).
struct SurfaceAddWaterIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.water.title"
    static let description = IntentDescription("surfaces.intent.water.description")

    @Parameter(title: "surfaces.intent.water.amount", default: 250)
    var milliliters: Int

    init() {}

    init(milliliters: Int) {
        self.milliliters = milliliters
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard (1...5000).contains(milliliters) else { throw SurfaceIntentError.invalidAmount }
        guard let logWater = SurfaceIntentBridge.logWater else { throw SurfaceIntentError.unavailable }
        try await logWater(milliliters)
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.water.done \(milliliters)")))
    }
}

/// Démarre la séance du jour, ou reprend celle en cours (ouvre l'app).
struct SurfaceStartWorkoutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.workout.title"
    static let description = IntentDescription("surfaces.intent.workout.description")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceIntentBridge.open(.startWorkout)
        return .result()
    }
}

// MARK: Boutons de la Live Activity de séance

struct SurfaceCompleteSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.activity.completeSet"
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await SurfaceIntentBridge.prepareWorkout?()
        await WorkoutActivityBridge.perform(.completeSet)
        return .result()
    }
}

struct SurfaceAddRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.activity.addRest"
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await SurfaceIntentBridge.prepareWorkout?()
        await WorkoutActivityBridge.perform(.addRest)
        return .result()
    }
}

struct SurfaceSkipRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.activity.skipRest"
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await SurfaceIntentBridge.prepareWorkout?()
        await WorkoutActivityBridge.perform(.skipRest)
        return .result()
    }
}

/// − / + sur les répétitions de la série à faire, depuis l'écran verrouillé.
struct SurfaceAdjustRepsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.activity.adjustReps"
    static let isDiscoverable = false

    @Parameter(title: "surfaces.activity.adjustReps.more")
    var more: Bool

    init() {}

    init(more: Bool) {
        self.more = more
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await SurfaceIntentBridge.prepareWorkout?()
        await WorkoutActivityBridge.perform(more ? .moreReps : .fewerReps)
        return .result()
    }
}

struct SurfaceTogglePauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.activity.togglePause"
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await SurfaceIntentBridge.prepareWorkout?()
        await WorkoutActivityBridge.perform(.togglePause)
        return .result()
    }
}
