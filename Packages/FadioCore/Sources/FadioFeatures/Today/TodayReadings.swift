import Foundation

/// L'état d'une valeur dans une carte d'Aujourd'hui. Règle : une absence ne s'affiche jamais comme un zéro
/// (jamais « 0 kg », jamais « 0 pas » quand rien n'a été mesuré).
public enum TodayReading: Equatable, Sendable {
    /// Pas encore lue : la carte montre un squelette.
    case loading
    /// Lecture impossible et rien en cache.
    case failed
    /// Rien de mesuré : « — » et une action pour l'ajouter.
    case missing
    /// Une vraie valeur. `ageDays` > 0 : la plus récente, prise un jour antérieur (« il y a 3 j »).
    case value(Double, ageDays: Int)

    public var value: Double? {
        if case .value(let value, _) = self { return value }
        return nil
    }

    public var ageDays: Int? {
        if case .value(_, let age) = self { return age }
        return nil
    }

    /// Vrai quand la valeur ne date pas du jour affiché.
    public var isOld: Bool { (ageDays ?? 0) > 0 }
}

public enum TodayReadings {
    /// Nombre de jours de `from` à `to` (positif si `to` est après). Calcul en UTC : pas de piège d'heure d'été.
    public static func days(from: DayKey, to: DayKey) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let start = calendar.date(from: DateComponents(year: from.year, month: from.month, day: from.day)),
              let end = calendar.date(from: DateComponents(year: to.year, month: to.month, day: to.day)) else { return 0 }
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// Une mesure qui n'existe pas à zéro (les pas : la base garde 0 par défaut quand rien n'est arrivé).
    public static func counted(_ value: Double?) -> TodayReading {
        guard let value, value > 0 else { return .missing }
        return .value(value, ageDays: 0)
    }

    /// Le poids à montrer pour `day` : la pesée du jour, sinon la plus récente avant ce jour (avec son âge,
    /// au plus `maxAgeDays`). Sans pesée : chargement, échec ou absence, selon l'état de l'historique.
    public static func weight(dayWeight: Double?, history: [WeightPoint], on day: DayKey,
                              historyLoading: Bool, historyFailed: Bool, maxAgeDays: Int = 28) -> TodayReading {
        if let dayWeight, dayWeight > 0 { return .value(dayWeight, ageDays: 0) }
        let latest = history
            .filter { $0.kg > 0 && $0.day <= day }
            .max { $0.day < $1.day }
        if let latest {
            let age = days(from: latest.day, to: day)
            if age <= maxAgeDays { return .value(latest.kg, ageDays: max(age, 0)) }
        }
        if historyLoading { return .loading }
        if historyFailed { return .failed }
        return .missing
    }
}

// MARK: - Score des objectifs du jour

/// « n sur 5 » : objectifs atteints sur objectifs suivis.
public struct DailyGoalScore: Equatable, Sendable {
    public let met: Int
    public let total: Int

    public init(met: Int, total: Int) {
        self.met = met
        self.total = total
    }

    public init(goals: [DailyGoal]) {
        self.init(met: goals.filter(\.isMet).count, total: goals.count)
    }

    /// Remplissage de l'anneau (0…1).
    public var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(met) / Double(total), 0), 1)
    }

    public var isComplete: Bool { total > 0 && met >= total }
}
