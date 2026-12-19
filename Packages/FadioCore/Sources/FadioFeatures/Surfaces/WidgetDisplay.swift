import Foundation

/// La mascotte d'un widget (une seule, petite) : elle suit la prochaine action, selon la DA.
public enum WidgetMascot: String, Sendable {
    /// En retard sur l'eau.
    case hydrate
    /// Séance en cours.
    case letsgo
    /// Tout est fait.
    case celebrate
    /// Objectif d'énergie à plus de 70 %.
    case thumbs
}

/// Règles d'affichage des widgets (aucune valeur de l'API n'est recalculée : seulement des parts d'objectif).
public extension WidgetSnapshot {
    var kcalFraction: Double? { Self.fraction(kcalIn, of: kcalGoal) }
    var waterFraction: Double? { Self.fraction(waterLiters, of: waterGoalLiters) }
    var stepsFraction: Double? { Self.fraction(steps, of: stepsGoal) }
    var proteinFraction: Double? { Self.fraction(proteinGrams, of: proteinGoalGrams) }

    /// Vrai si l'API dit que l'apport dépasse l'objectif.
    var isOverKcal: Bool { kcalStatus == "over" }

    /// La pose de la mascotte, ou nil (pas de mascotte quand rien de particulier n'est à dire).
    var mascot: WidgetMascot? {
        switch nextAction {
        case .resumeWorkout: return .letsgo
        case .drinkWater: return .hydrate
        case .allSet: return .celebrate
        case .weighIn, .logMeal:
            if let fraction = kcalFraction, fraction >= 0.7, !isOverKcal { return .thumbs }
            return nil
        }
    }
}
