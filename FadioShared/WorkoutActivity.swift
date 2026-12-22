import Foundation
import FadioFeatures
#if canImport(ActivityKit)
import ActivityKit

/// CONTRAT entre l'agent Séance (démarre, met à jour, termine l'activité) et l'agent Surfaces (son affichage).
/// Les textes sont déjà formatés et traduits par l'app : l'extension ne fait que les afficher.
struct WorkoutActivityAttributes: ActivityAttributes {
    /// La même carte que le widget Séance (`FadioFeatures/Surfaces/WorkoutSurface.swift`, testée).
    typealias ContentState = LiveSessionCard

    /// Nom de la séance (« Push A »).
    var sessionName: String
    /// Début de la séance : reconnaît l'activité après un redémarrage (le chrono suit `clockStart`).
    var startedAt: Date
}
#endif

/// Les boutons de la Live Activity et des widgets interactifs (intents exécutés dans le processus de l'app).
enum WorkoutActivityAction: String, Codable, Sendable, CaseIterable {
    case completeSet
    case addRest
    case skipRest
    case togglePause
    case fewerReps
    case moreReps
}

/// L'app branche ici sa séance en direct (agent Séance) ; les intents (agent Surfaces) l'appellent.
@MainActor
enum WorkoutActivityBridge {
    static var handler: ((WorkoutActivityAction) async -> Void)?

    static func perform(_ action: WorkoutActivityAction) async {
        await handler?(action)
    }
}
