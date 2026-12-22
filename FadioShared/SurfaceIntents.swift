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
    /// Ajoute un aliment habituel (identifiant de `QuickFood`) au repas du moment.
    static var addFood: ((String) async throws -> Void)?
    static var startFast: (() async throws -> FastingStart)?
    static var endFast: (() async throws -> Void)?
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
    case noWorkout
    /// Les aliments que Siri n'a pas reconnus ; vide : rien compris.
    case unknownFood([String])

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: return "surfaces.intent.error.signedOut"
        case .unavailable: return "surfaces.intent.error.unavailable"
        case .invalidAmount: return "surfaces.intent.error.invalidAmount"
        case .invalidWeight: return "surfaces.intent.error.invalidWeight"
        case .noWorkout: return "surfaces.intent.error.noWorkout"
        case .unknownFood(let names):
            guard !names.isEmpty else { return "surfaces.intent.error.unknownMeal" }
            return "surfaces.intent.error.unknownFood \(names.formatted(.list(type: .and)))"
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

/// Ouvre le viseur (code-barres ou photo de l'assiette).
struct SurfaceOpenCameraIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.camera.title"
    static let description = IntentDescription("surfaces.intent.camera.description")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceIntentBridge.open(.camera(.auto))
        return .result()
    }
}

/// Ouvre l'ajout d'un repas, au moment de la journée.
struct SurfaceOpenMealIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.meal.open.title"
    static let description = IntentDescription("surfaces.intent.meal.open.description")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceIntentBridge.open(.meal(slotKey: nil, query: nil))
        return .result()
    }
}

/// Un aliment du widget Repas rapide, ajouté avec sa portion habituelle.
struct SurfaceAddFoodIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.food.title"
    static let isDiscoverable = false

    @Parameter(title: "surfaces.intent.food.title")
    var foodID: String

    init() {}

    init(foodID: String) {
        self.foodID = foodID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let addFood = SurfaceIntentBridge.addFood else { throw SurfaceIntentError.unavailable }
        try await addFood(foodID)
        return .result()
    }
}

// MARK: Jeûne

/// Commence un jeûne maintenant, avec le rythme choisi dans l'app (Siri, widget).
struct SurfaceStartFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.fast.start.title"
    static let description = IntentDescription("surfaces.intent.fast.start.description")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let startFast = SurfaceIntentBridge.startFast else { throw SurfaceIntentError.unavailable }
        let start = try await startFast()
        let end = start.session.targetEnd.formatted(date: .omitted, time: .shortened)
        if start.wasRunning {
            return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.fast.running \(end)")))
        }
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.fast.started \(end)")))
    }
}

/// Termine le jeûne en cours (bouton proposé une fois l'objectif atteint).
struct SurfaceEndFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "surfaces.intent.fast.end.title"
    static let description = IntentDescription("surfaces.intent.fast.end.description")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let endFast = SurfaceIntentBridge.endFast else { throw SurfaceIntentError.unavailable }
        try await endFast()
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
