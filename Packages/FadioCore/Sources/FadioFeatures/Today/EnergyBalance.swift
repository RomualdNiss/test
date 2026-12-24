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

    /// Aujourd'hui, rien de noté veut dire 0 mangé et tout l'objectif devant soi. Un jour passé sans repas reste
    /// inconnu : on ne sait pas s'il a été oublié.
    public func started(isToday: Bool) -> EnergyBalance {
        guard isToday, eaten == nil else { return self }
        var copy = self
        copy.eaten = 0
        copy.remaining = remaining ?? goal
        return copy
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
    /// La balance se lit de part et d'autre de zéro : déficit à gauche, surplus à droite.
    public var axis: BalanceAxis?

    public var id: DailyGoalKind { kind }
}

/// Une barre centrée sur 0, avec un repère pour la cible. Positions de −1 (bord gauche) à 1 (bord droit).
public struct BalanceAxis: Equatable, Sendable {
    public var value: Double?
    public var goal: Double?

    /// L'échelle est la même des deux côtés et garde de la marge autour de la plus grande des deux valeurs :
    /// ni la barre ni le repère ne touchent le bord. Au moins 500 kcal, pour qu'un petit écart reste petit.
    public init(balance: Double?, goal: Double?) {
        let scale = max(abs(balance ?? 0), abs(goal ?? 0)) * 1.25
        let half = max(scale, 500)
        value = balance.map { $0 / half }
        self.goal = goal.map { $0 / half }
    }
}

public enum DailyGoals {
    /// Les objectifs du jour, tels que l'API les juge. En plan Facile (`planLevel == "easy"`), l'activité et les pas
    /// ne sont pas suivis (comme sur FitTrack). `extraWater` : l'eau notée sur l'iPhone, pas encore relue.
    /// `isToday` : rien de noté vaut 0 pour ce qui se note à la main (repas, eau).
    public static func build(summary: DaySummary, extraWater: Double = 0, isToday: Bool = false) -> [DailyGoal] {
        let energy = EnergyBalance(summary: summary).started(isToday: isToday)
        let status = summary.status
        let goals = summary.goals
        // Eau d'un jour passé : rien de noté = absente (« — »), pas « 0 l ».
        let water: Double? = (summary.entry?.water == nil && extraWater <= 0 && !isToday) ? nil : (summary.entry?.water ?? 0) + extraWater
        // Pas : la base garde 0 par défaut, un 0 veut dire « pas de données ».
        let steps = TodayReadings.counted(summary.entry?.steps).value
        let easy = summary.planLevel == "easy"

        func progress(_ value: Double?, _ goal: Double?) -> Double {
            guard let value, let goal, goal > 0 else { return 0 }
            return min(max(value / goal, 0), 1)
        }

        // Manger plus que prévu valide l'objectif : la balance, juste en dessous, dit le surplus.
        // Sauf en perte de poids, où dépasser n'est pas réussir.
        let eatenDone = (status?.kcalIn?.isOnTarget ?? false)
            || ((status?.kcalIn?.isOver ?? false) && (energy.balanceGoal ?? 0) >= 0)
        var result: [DailyGoal] = []
        result.append(DailyGoal(kind: .eaten, value: energy.eaten, goal: energy.goal, progress: progress(energy.eaten, energy.goal),
                                isMet: eatenDone))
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
        // Un surplus ne remplit pas un objectif de déficit (et inversement).
        let sameDirection = (energy.balance ?? 0) * (energy.balanceGoal ?? 0) > 0
        result.append(DailyGoal(kind: .balance, value: energy.balance, goal: energy.balanceGoal,
                                progress: energy.balanceOnTarget ? 1
                                    : sameDirection ? progress(energy.balance.map(abs), energy.balanceGoal.map(abs)) : 0,
                                isMet: energy.balanceOnTarget,
                                axis: BalanceAxis(balance: energy.balance, goal: energy.balanceGoal)))
        return result
    }

    /// Ce qu'il reste pour boucler l'eau et les pas (l'eau en attente comptée).
    public static func remaining(summary: DaySummary, extraWater: Double = 0) -> (waterLiters: Double?, steps: Double?) {
        let water = summary.waterRemaining(extra: extraWater)
        return (water.flatMap { $0 > 0.001 ? $0 : nil }, summary.stepsRemaining.flatMap { $0 > 0 ? $0 : nil })
    }

    /// La phrase à côté du score : ce qu'il reste, « c'est bon » seulement si l'eau ET les pas sont vraiment
    /// atteints, et rien du tout quand on ne sait pas (pas d'objectif, pas encore de pas reçus).
    public enum Message: Equatable, Sendable {
        case waterAndSteps(liters: Double, steps: Double)
        case water(liters: Double)
        case steps(Double)
        case allDone
    }

    public static func message(summary: DaySummary, extraWater: Double = 0) -> Message? {
        let left = remaining(summary: summary, extraWater: extraWater)
        switch (left.waterLiters, left.steps) {
        case let (water?, steps?): return .waterAndSteps(liters: water, steps: steps)
        case let (water?, nil): return .water(liters: water)
        case let (nil, steps?): return .steps(steps)
        case (nil, nil):
            let goals = build(summary: summary, extraWater: extraWater).filter { $0.kind == .water || $0.kind == .steps }
            return !goals.isEmpty && goals.allSatisfy(\.isMet) ? .allDone : nil
        }
    }
}
