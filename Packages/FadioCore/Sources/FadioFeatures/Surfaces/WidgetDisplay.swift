import Foundation

/// La mascotte d'un widget (une seule, petite) : elle suit la prochaine action, selon la DA.
public enum WidgetMascot: String, CaseIterable, Sendable {
    /// Boire.
    case hydrate
    /// Séance en cours.
    case letsgo
    /// Tout est fait.
    case celebrate
    /// Se peser, ou un conseil.
    case tip
    /// Noter son repas.
    case apple
    /// Bonjour : nouvelle journée, ou app pas encore ouverte.
    case hello
    /// La semaine de sport.
    case lift
    /// Le jeûne au repos.
    case rest
}

/// Règles d'affichage des widgets (aucune valeur de l'API n'est recalculée : seulement des parts d'objectif).
public extension WidgetSnapshot {
    var kcalFraction: Double? { Self.fraction(kcalIn, of: kcalGoal) }
    var waterFraction: Double? { Self.fraction(waterLiters, of: waterGoalLiters) }
    var stepsFraction: Double? { Self.fraction(measuredSteps, of: stepsGoal) }

    /// Le poids du jour s'il a été pesé. Un instantané écrit par une version précédente peut encore porter 0.
    var measuredWeightKg: Double? { MeasuredValues.present(weightKg) }
    /// Les pas du jour s'il y en a (même raison) ; sans pas, le widget montre « — », jamais « 0 ».
    var measuredSteps: Double? { MeasuredValues.present(steps) }
    var proteinFraction: Double? { Self.fraction(proteinGrams, of: proteinGoalGrams) }

    var carbsFraction: Double? { Self.fraction(carbsGrams, of: carbsGoalGrams) }
    var fatFraction: Double? { Self.fraction(fatGrams, of: fatGoalGrams) }

    /// Ce qui manque pour atteindre l'objectif (négatif s'il est dépassé) ; nil sans objectif.
    static func left(_ value: Double?, of goal: Double?) -> Double? {
        guard let goal, goal > 0 else { return nil }
        return goal - (value ?? 0)
    }

    /// Vrai si l'API dit que l'apport dépasse l'objectif.
    var isOverKcal: Bool { kcalStatus == "over" }

    /// La pose de la mascotte : chaque action a la sienne, pour que toutes se présentent pareil.
    var mascot: WidgetMascot {
        switch nextAction {
        case .resumeWorkout: return .letsgo
        case .drinkWater: return .hydrate
        case .logMeal: return .apple
        case .weighIn: return .tip
        case .allSet: return .celebrate
        }
    }
}
