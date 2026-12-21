import Foundation

/// Le type d'activité d'une séance partagée, pour la pastille de la carte du fil.
/// L'API ne le donne pas : on le déduit de ce que la séance porte (valeur typée, la vue choisit icône et couleur).
public enum SocialActivityKind: Equatable, Sendable {
    /// Musculation : charges, séries ou exercices listés.
    case strength
    /// Course : une distance ou un tracé.
    case run
    /// Cardio sans distance : seulement une durée ou des calories.
    case cardio

    /// Nil quand la séance ne dit rien (pas de pastille plutôt qu'une pastille fausse).
    public static func of(_ workout: SharedWorkoutSummary) -> SocialActivityKind? {
        if (workout.distanceKm ?? 0) > 0 || workout.route.count >= 2 { return .run }
        let lifted = (workout.totalVolumeKg ?? 0) > 0
            || (workout.setCount ?? 0) > 0
            || !workout.exercises.isEmpty
            || (workout.exerciseCount ?? 0) > 0
        if lifted { return .strength }
        if (workout.durationSec ?? 0) > 0 || (workout.activeCalories ?? 0) > 0 { return .cardio }
        return nil
    }
}
