import Foundation

// MARK: - Résumé du soir

/// Un point du résumé du soir. Les vues traduisent ; ici, seulement les valeurs.
public enum EveningPoint: Equatable, Sendable {
    /// La balance du jour ; `onTarget` selon le serveur.
    case calories(balance: Double?, onTarget: Bool)
    case protein(grams: Double, goal: Double)
    case water(liters: Double, goal: Double)
    case steps(Double, goal: Double)
    /// La séance du jour : faite, ou prévue et pas faite.
    case workout(name: String?, done: Bool)
}

/// Le résumé du soir : ce qui a marché, ce qui reste à rattraper demain, et le plan du lendemain.
public struct EveningRecap: Equatable, Sendable {
    public var wins: [EveningPoint]
    public var toCatchUp: [EveningPoint]
    /// La séance prévue demain, s'il y en a une.
    public var tomorrowWorkout: SessionRef?
    /// L'apport visé demain (celui d'aujourd'hui, à défaut de mieux).
    public var tomorrowKcalGoal: Double?

    public var goalsMet: Int { wins.count }
    public var goalsTotal: Int { wins.count + toCatchUp.count }
    public var isEmpty: Bool { goalsTotal == 0 }

    /// Seuil des protéines : 90 % de l'objectif compte comme atteint.
    public static let proteinTolerance = 0.9

    public static func build(summary: DaySummary?, sessions: [WorkoutSession], extraWater: Double = 0,
                             tomorrowSessions: [WorkoutSession] = []) -> EveningRecap {
        var wins: [EveningPoint] = []
        var misses: [EveningPoint] = []
        func file(_ point: EveningPoint, _ ok: Bool) { if ok { wins.append(point) } else { misses.append(point) } }

        if let summary {
            let energy = EnergyBalance(summary: summary)
            if energy.balance != nil || energy.eaten != nil {
                let onTarget = energy.balanceOnTarget || (summary.status?.kcalIn?.isOnTarget ?? false)
                file(.calories(balance: energy.balance, onTarget: onTarget), onTarget)
            }
            if let protein = summary.entry?.p, let goal = summary.goals?.macros?.proteinGoal, goal > 0 {
                file(.protein(grams: protein, goal: goal), protein >= goal * proteinTolerance)
            }
            if let goal = summary.goals?.hydration, goal > 0 {
                let water = (summary.entry?.water ?? 0) + extraWater
                file(.water(liters: water, goal: goal), water >= goal)
            }
            if summary.planLevel != "easy", let goal = summary.goals?.steps, goal > 0 {
                let steps = summary.entry?.steps ?? 0
                file(.steps(steps, goal: goal), steps >= goal)
            }
        }
        let relevant = sessions.filter { $0.statusValue != .cancelled }
        if let done = relevant.first(where: { $0.statusValue == .completed }) {
            wins.append(.workout(name: done.name, done: true))
        } else if let planned = relevant.first(where: { $0.statusValue == .planned || $0.statusValue == .inProgress }) {
            misses.append(.workout(name: planned.name, done: false))
        }
        let tomorrow = tomorrowSessions.first { $0.statusValue == .planned }.map { SessionRef(id: $0.id, name: $0.name) }
        return EveningRecap(wins: wins, toCatchUp: misses, tomorrowWorkout: tomorrow, tomorrowKcalGoal: summary?.goals?.kcalIn)
    }

    /// Le résumé du soir se propose à partir de 19 h.
    public static func isEvening(hour: Int) -> Bool { hour >= 19 }
}

// MARK: - Sommeil et performances

/// Sommeil et séances : la nuit d'avant (le sommeil noté le jour de la séance) comparée à l'effort fourni.
public struct SleepPerformance: Equatable, Sendable {
    /// Moyenne de sommeil sur 7 jours (heures).
    public var averageSleep: Double?
    /// Dette de sommeil sur 7 jours par rapport à `target` (heures, ≥ 0).
    public var sleepDebt: Double?
    public var averageHRV: Double?
    public var averageRestingHR: Double?
    /// Effort moyen (kcal actives) après une nuit courte / longue, en écart relatif à la moyenne (−0,06 = −6 %).
    public var shortNightDelta: Double?
    public var longNightDelta: Double?
    /// Nombre de séances comparées.
    public var comparedSessions: Int

    /// Seuil entre une nuit courte et une nuit longue (heures).
    public static let threshold = 7.0
    public static let target = 7.5
    /// Il faut au moins deux séances de chaque côté pour comparer.
    public static let minimumPerGroup = 2

    public var canCompare: Bool { shortNightDelta != nil && longNightDelta != nil }

    public static func build(entries: [DayEntry], sessions: [WorkoutSession], endingAt end: DayKey) -> SleepPerformance {
        let byDay = Dictionary(entries.compactMap { e in e.day.map { ($0, e) } }, uniquingKeysWith: { first, _ in first })
        let weekStart = end.adding(days: -6)
        let week = entries.filter { ($0.day.map { $0 >= weekStart && $0 <= end }) ?? false }
        let sleeps = week.compactMap(\.sleepHours).filter { $0 > 0 }
        let averageSleep = mean(sleeps)
        let debt: Double? = sleeps.isEmpty ? nil : sleeps.reduce(0) { $0 + max(target - $1, 0) }

        var short: [Double] = []
        var long: [Double] = []
        for session in sessions where session.statusValue == .completed {
            guard let day = session.entryDay, let effort = session.energy?.activeCalories, effort > 0,
                  let sleep = byDay[day]?.sleepHours, sleep > 0 else { continue }
            if sleep < threshold { short.append(effort) } else { long.append(effort) }
        }
        var shortDelta: Double?
        var longDelta: Double?
        if short.count >= minimumPerGroup, long.count >= minimumPerGroup, let all = mean(short + long), all > 0,
           let s = mean(short), let l = mean(long) {
            shortDelta = s / all - 1
            longDelta = l / all - 1
        }
        return SleepPerformance(averageSleep: averageSleep, sleepDebt: debt,
                                averageHRV: mean(week.compactMap(\.hrv)), averageRestingHR: mean(week.compactMap(\.restingHr)),
                                shortNightDelta: shortDelta, longNightDelta: longDelta, comparedSessions: short.count + long.count)
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

// MARK: - Séries

public enum TodayStreaks {
    /// Les séries à montrer : celles en cours d'abord, la plus longue en tête.
    public static func ordered(_ streaks: [GamificationSummary.Streak]) -> [GamificationSummary.Streak] {
        streaks.filter { !$0.key.isEmpty }.sorted { lhs, rhs in
            let l = lhs.current ?? 0, r = rhs.current ?? 0
            return l == r ? lhs.key < rhs.key : l > r
        }
    }
}
