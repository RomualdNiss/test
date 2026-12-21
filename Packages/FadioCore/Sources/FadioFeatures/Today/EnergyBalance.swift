import Foundation

/// Le détail de la balance énergétique du jour, lu dans `/days/:date`.
/// Seule la part « métabolisme et vie quotidienne » est déduite pour l'affichage : c'est ce qui reste de la
/// dépense totale du serveur une fois l'activité et la digestion (TEF) retirées.
public struct EnergyBalance: Equatable, Sendable {
    /// Consommé (kcal).
    public var eaten: Double?
    /// Apport visé ce jour (bonus adaptatif compris).
    public var goal: Double?
    /// Ce qui reste à manger selon le serveur.
    public var remaining: Double?
    /// Dépense totale (métabolisme + activité + digestion).
    public var totalOut: Double?
    public var active: Double?
    public var tef: Double?
    /// Consommé − dépensé (négatif = déficit).
    public var balance: Double?
    /// La balance visée par le plan.
    public var balanceGoal: Double?
    public var activeGoal: Double?
    public var totalOutGoal: Double?
    public var adaptiveBonus: Double?
    public var steps: Double?
    /// Le serveur juge la balance dans la cible.
    public var balanceOnTarget: Bool

    public init(summary: DaySummary) {
        let energy = summary.energy
        let entry = summary.entry
        eaten = energy?.kcalIn ?? entry?.kcalIn
        goal = summary.goals?.kcalIn
        remaining = summary.status?.kcalIn?.remaining
        totalOut = energy?.kcalOut ?? entry?.kcalOut
        active = energy?.activeKcal
        tef = energy?.tef ?? entry?.tef
        balance = energy?.balance ?? entry?.balance
        balanceGoal = summary.goals?.balance
        activeGoal = summary.goals?.activeKcal
        totalOutGoal = summary.goals?.totalOut
        adaptiveBonus = summary.goals?.kcalInAdaptiveBonus
        steps = entry?.steps
        balanceOnTarget = summary.status?.balance?.isOnTarget ?? false
    }

    /// Métabolisme de base et vie quotidienne : la dépense totale moins l'activité et la digestion (jamais négatif).
    public var base: Double? {
        guard let totalOut else { return nil }
        return max(totalOut - (active ?? 0) - (tef ?? 0), 0)
    }

    /// Les trois parts de la dépense, en fractions de la dépense totale (somme = 1), pour la barre empilée.
    public var outShares: (base: Double, active: Double, tef: Double)? {
        guard let totalOut, totalOut > 0, let base else { return nil }
        let activeShare = min(max((active ?? 0) / totalOut, 0), 1)
        let tefShare = min(max((tef ?? 0) / totalOut, 0), 1)
        return (base / totalOut, activeShare, tefShare)
    }

    /// Part de l'apport visé déjà consommée (0…1).
    public var eatenProgress: Double {
        guard let eaten, let goal, goal > 0 else { return 0 }
        return min(max(eaten / goal, 0), 1)
    }

    /// Pourcentage affiché au centre de l'anneau (non borné à 100).
    public var eatenPercent: Int? {
        guard let eaten, let goal, goal > 0 else { return nil }
        return Int((eaten / goal * 100).rounded())
    }

    /// Vrai quand il y a de quoi afficher le héros.
    public var hasData: Bool { eaten != nil || totalOut != nil || goal != nil }
}

/// Une journée dans l'historique de balance.
public struct BalanceDay: Equatable, Identifiable, Sendable {
    public let day: DayKey
    public var balance: Double?
    public var kcalIn: Double?
    public var isToday: Bool

    public var id: DayKey { day }
}

public enum EnergyHistory {
    /// Les `count` derniers jours jusqu'à `end` inclus (du plus ancien au plus récent), avec la balance enregistrée.
    /// `todayBalance` remplace la valeur du jour (celle de `/days/:date`, plus fraîche que la liste).
    public static func lastDays(entries: [DayEntry], endingAt end: DayKey, count: Int = 7,
                                todayBalance: Double? = nil) -> [BalanceDay] {
        let byDay = Dictionary(entries.compactMap { entry in entry.day.map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
        return (0..<max(count, 0)).reversed().map { back in
            let day = end.adding(days: -back)
            let entry = byDay[day]
            let isEnd = back == 0
            return BalanceDay(day: day, balance: isEnd ? (todayBalance ?? entry?.balance) : entry?.balance,
                              kcalIn: entry?.kcalIn, isToday: isEnd)
        }
    }

    /// La balance moyenne des jours renseignés (jour en cours exclu : il n'est pas fini).
    public static func average(_ days: [BalanceDay], includingToday: Bool = false) -> Double? {
        let values = days.filter { includingToday || !$0.isToday }.compactMap(\.balance)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// L'échelle commune des barres (la plus grande valeur absolue, objectif compris), jamais nulle.
    public static func scale(_ days: [BalanceDay], goal: Double?) -> Double {
        let values = days.compactMap(\.balance).map(abs) + [abs(goal ?? 0)]
        return max(values.max() ?? 0, 1)
    }
}

// MARK: - Objectifs du jour

/// Les objectifs du jour montrés d'un coup d'œil.
public enum DailyGoalKind: String, CaseIterable, Sendable {
    case eaten, active, water, steps, balance
}

public struct DailyGoal: Equatable, Identifiable, Sendable {
    public let kind: DailyGoalKind
    public var value: Double?
    public var goal: Double?
    /// 0…1 pour remplir la forme.
    public var progress: Double
    public var isMet: Bool

    public var id: DailyGoalKind { kind }
}

public enum DailyGoals {
    /// Les objectifs du jour, tels que l'API les juge. En plan Facile (`planLevel == "easy"`), l'activité et les pas
    /// ne sont pas suivis (comme sur FitTrack). `extraWater` : l'eau notée sur l'iPhone, pas encore relue.
    public static func build(summary: DaySummary, extraWater: Double = 0) -> [DailyGoal] {
        let energy = EnergyBalance(summary: summary)
        let status = summary.status
        let goals = summary.goals
        // Eau : rien de noté et rien en attente = absente (« — »), pas « 0 l ».
        let water: Double? = (summary.entry?.water == nil && extraWater <= 0) ? nil : (summary.entry?.water ?? 0) + extraWater
        // Pas : la base garde 0 par défaut, un 0 veut dire « pas de données ».
        let steps = TodayReadings.counted(summary.entry?.steps).value
        let easy = summary.planLevel == "easy"

        func progress(_ value: Double?, _ goal: Double?) -> Double {
            guard let value, let goal, goal > 0 else { return 0 }
            return min(max(value / goal, 0), 1)
        }

        var result: [DailyGoal] = []
        result.append(DailyGoal(kind: .eaten, value: energy.eaten, goal: energy.goal, progress: progress(energy.eaten, energy.goal),
                                isMet: status?.kcalIn?.isOnTarget ?? false))
        if !easy {
            result.append(DailyGoal(kind: .active, value: energy.active, goal: energy.activeGoal,
                                    progress: progress(energy.active, energy.activeGoal),
                                    isMet: (energy.active ?? 0) > 0 && progress(energy.active, energy.activeGoal) >= 1))
        }
        let waterGoal = goals?.hydration
        let waterDone = (status?.hydration?.isOnTarget ?? false) || progress(water, waterGoal) >= 1
        result.append(DailyGoal(kind: .water, value: water, goal: waterGoal, progress: progress(water, waterGoal), isMet: waterDone))
        if !easy {
            let stepsDone = (status?.steps?.isOnTarget ?? false) || progress(steps, goals?.steps) >= 1
            result.append(DailyGoal(kind: .steps, value: steps, goal: goals?.steps, progress: progress(steps, goals?.steps), isMet: stepsDone))
        }
        result.append(DailyGoal(kind: .balance, value: energy.balance, goal: energy.balanceGoal,
                                progress: energy.balanceOnTarget ? 1 : progress(energy.balance.map(abs), energy.balanceGoal.map(abs)),
                                isMet: energy.balanceOnTarget))
        return result
    }

    /// Ce qu'il reste pour boucler l'eau et les pas (le reste du serveur, moins l'eau en attente).
    public static func remaining(summary: DaySummary, extraWater: Double = 0) -> (waterLiters: Double?, steps: Double?) {
        let water = summary.status?.hydration?.remaining.map { max($0 - extraWater, 0) }
        let steps = summary.planLevel == "easy" ? nil : summary.status?.steps?.remaining.map { max($0, 0) }
        return (water.flatMap { $0 > 0.001 ? $0 : nil }, steps.flatMap { $0 > 0 ? $0 : nil })
    }
}
