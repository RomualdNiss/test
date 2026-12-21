// Fichier du domaine Séance (agent Séance). Les cas marqués CONTRAT sont utilisés par
// d'autres domaines : ne pas les renommer. Ajouter des cas est libre.

/// Comment une séance en direct commence.
public enum WorkoutStart: Hashable, Identifiable, Sendable {
    /// CONTRAT : une séance prévue (statut planned).
    case planned(sessionId: String)
    /// CONTRAT : reprendre une séance en cours (in_progress), sur cet appareil ou un autre.
    case resume(sessionId: String)
    /// CONTRAT : un jour de programme.
    case routineDay(routineId: String, dayId: String, name: String)
    /// CONTRAT : une séance libre.
    case empty(name: String?)

    public var id: Self { self }
}

public enum WorkoutSheet: Hashable, Sendable {
    /// CONTRAT : la liste des programmes.
    case programs
    /// CONTRAT : un programme.
    case routine(id: String)
    /// CONTRAT : le catalogue d'exercices.
    case exerciseCatalog
    /// CONTRAT : la progression et les records d'un exercice.
    case exerciseProgress(exerciseId: String, name: String?)
    /// CONTRAT : l'historique des séances.
    case history
    /// CONTRAT : une séance passée (lecture).
    case session(id: String)
    /// CONTRAT : planifier un programme sur des semaines.
    case schedule(routineId: String?)

    // Refonte, lot 3 (cas libres, pas encore utilisés hors du domaine).
    /// La fiche d'un exercice à onglets (technique, progression, historique, réglages).
    case exercise(exerciseId: String, name: String?)
    /// La progression de tous les exercices (1RM estimés, frise des records).
    case progression
    /// La charge d'entraînement (7 j / 28 j, volume par semaine, muscles, cardio).
    case trainingLoad
    /// Le calculateur de disques (charge de départ facultative).
    case plates(weightKg: Double?)
    /// L'échauffement d'une charge de travail.
    case warmup(weightKg: Double?)
    /// Une activité (escalade, padel…) estimée et ajoutée à la journée.
    case activities
    /// La séance express (15, 25 ou 35 min).
    case express
    /// La séance à deux, sur cet iPhone.
    case duo
}

public enum WorkoutFullScreen: Hashable, Sendable {
    /// CONTRAT : le bilan d'une séance terminée (records, badges, partage).
    case summary(sessionId: String)
}
