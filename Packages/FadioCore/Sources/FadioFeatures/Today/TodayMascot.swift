import Foundation

/// Le moment de la journée, pour la salutation.
public enum TodayGreeting: String, Equatable, Sendable {
    case morning, afternoon, evening, night

    public static func at(hour: Int) -> TodayGreeting {
        switch hour {
        case 5..<12: return .morning
        case 12..<18: return .afternoon
        case 18..<22: return .evening
        default: return .night
        }
    }
}

/// Les poses de la mascotte utilisées par Aujourd'hui (direction artistique, « usage par pose »).
/// L'app les traduit en images ; ici, seulement la règle.
public enum TodayMascotPose: String, Equatable, Sendable {
    /// Premier coup d'œil du matin.
    case hello
    /// Séance à l'heure.
    case letsGo
    /// Objectif à plus de 70 %.
    case keepGoing
    /// En retard sur l'eau.
    case hydrate
    /// Tout est bouclé.
    case celebrate
    /// Lundi : le bilan de la semaine.
    case insights
    /// Découverte, état vide.
    case tip
    /// Nuit, jour de repos.
    case rest
    /// Hors ligne.
    case offline
}

/// Ce que la règle sait du moment.
public struct TodayMascotInput: Equatable, Sendable {
    public var hour: Int
    public var isOffline: Bool
    public var isRestDay: Bool
    public var isEmptyDay: Bool
    public var now: NowItem?
    /// Part de l'apport visé déjà consommée (0…1).
    public var eatenProgress: Double
    /// Tous les objectifs du jour sont atteints : la seule raison de dire « tout est fait ».
    public var goalsComplete: Bool

    public init(hour: Int, isOffline: Bool = false, isRestDay: Bool = false, isEmptyDay: Bool = false,
                now: NowItem? = nil, eatenProgress: Double = 0, goalsComplete: Bool = false) {
        self.hour = hour
        self.isOffline = isOffline
        self.isRestDay = isRestDay
        self.isEmptyDay = isEmptyDay
        self.now = now
        self.eatenProgress = eatenProgress
        self.goalsComplete = goalsComplete
    }
}

public enum TodayMascot {
    /// La pose de l'en-tête. Une seule mascotte à l'écran : c'est celle-ci.
    /// Ordre : hors ligne, nuit (22 h – 5 h), jour de repos, puis le matin (Hello avant 11 h),
    /// puis ce que dit la carte Maintenant, puis l'avancement de la journée.
    public static func pose(_ input: TodayMascotInput) -> TodayMascotPose {
        if input.isOffline { return .offline }
        if input.hour >= 22 || input.hour < 5 { return .rest }
        if input.isRestDay { return .rest }
        if let now = input.now {
            switch now {
            case .resumeWorkout: return .letsGo
            case .plannedWorkout where input.hour >= 11: return .letsGo
            case .weeklyInsight: return .insights
            default: break
            }
        }
        if input.hour < 11 { return .hello }
        if input.isEmptyDay { return .tip }
        if let now = input.now {
            switch now {
            case .drinkWater: return .hydrate
            case .allDone, .logRecovery: if input.goalsComplete { return .celebrate }
            default: break
            }
        }
        return input.eatenProgress > 0.7 ? .keepGoing : .hello
    }
}
