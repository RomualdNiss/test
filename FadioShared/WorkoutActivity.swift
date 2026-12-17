import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// CONTRAT entre l'agent Séance (démarre, met à jour, termine l'activité) et l'agent Surfaces (son affichage).
/// Les textes sont déjà formatés et traduits par l'app : l'extension ne fait que les afficher.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// L'exercice en cours (« Développé couché »).
        var title: String
        /// La série visée, déjà formatée (« Série 2 sur 4 · 80 kg × 8 »).
        var detail: String
        /// Fin du repos en cours, pour un compte à rebours système (`Text(timerInterval:)`).
        var restEndsAt: Date?
        var completedSets: Int
        var totalSets: Int
        var isPaused: Bool
    }

    /// Nom de la séance (« Push A »).
    var sessionName: String
    /// Début de la séance, pour le chronomètre.
    var startedAt: Date
}
#endif

/// Les boutons de la Live Activity et des widgets interactifs (intents exécutés dans le processus de l'app).
enum WorkoutActivityAction: String, Codable, Sendable, CaseIterable {
    case completeSet
    case addRest
    case skipRest
    case togglePause
}

/// L'app branche ici sa séance en direct (agent Séance) ; les intents (agent Surfaces) l'appellent.
@MainActor
enum WorkoutActivityBridge {
    static var handler: ((WorkoutActivityAction) async -> Void)?

    static func perform(_ action: WorkoutActivityAction) async {
        await handler?(action)
    }
}
