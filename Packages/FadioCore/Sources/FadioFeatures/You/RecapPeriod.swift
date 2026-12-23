import Foundation

// « Mes stats » : la période du récap (semaine, mois, année). Mêmes règles que l'app web
// (src/lib/recapPeriod.js) : la semaine va du lundi au dimanche, et l'on ne dépasse jamais la période en cours.

/// Une semaine, un mois ou une année, repérée par son premier jour.
public struct RecapPeriod: Hashable, Sendable {
    public let kind: ShareRecapPeriod
    /// Le lundi, le 1er du mois ou le 1er janvier.
    public let start: DayKey

    /// La période qui contient ce jour.
    public init(_ kind: ShareRecapPeriod, containing day: DayKey) {
        self.kind = kind
        switch kind {
        case .week: start = day.adding(days: -Self.mondayIndex(of: day))
        case .month: start = Self.firstDay(year: day.year, month: day.month)
        case .year: start = Self.firstDay(year: day.year, month: 1)
        }
    }

    /// Lit une clé du web : `2026-10-26` (un lundi), `2026-10` ou `2026`. Nil si elle n'est pas valable.
    public init?(_ kind: ShareRecapPeriod, key: String) {
        let first: DayKey?
        switch kind {
        case .week: first = DayKey(key)
        case .month: first = DayKey(key + "-01")
        case .year: first = DayKey(key + "-01-01")
        }
        guard let first else { return nil }
        self.init(kind, containing: first)
        // Une clé de semaine est un lundi : un autre jour est refusé.
        if start != first { return nil }
    }

    /// La période qu'on ouvre d'abord : le mois qui vient de finir pendant ses trois premiers jours, sinon le mois en cours.
    public static func initial(today: DayKey) -> RecapPeriod {
        let month = RecapPeriod(.month, containing: today)
        return today.day <= headDays ? month.shifted(by: -1) : month
    }

    public static let headDays = 3

    /// Lundi = 0 … dimanche = 6.
    public static func mondayIndex(of day: DayKey) -> Int {
        // Le 1er janvier 2024 était un lundi.
        let offset = DayMath.days(from: firstDay(year: 2024, month: 1), to: day) % 7
        return offset < 0 ? offset + 7 : offset
    }

    public var key: String {
        switch kind {
        case .week: return start.rawValue
        case .month: return String(start.rawValue.prefix(7))
        case .year: return String(start.rawValue.prefix(4))
        }
    }

    /// Le dernier jour, inclus.
    public var end: DayKey { shifted(by: 1).start.adding(days: -1) }

    /// Tous les jours, bornes incluses.
    public var days: [DayKey] {
        let count = DayMath.days(from: start, to: end) + 1
        return (0..<max(count, 0)).map { start.adding(days: $0) }
    }

    /// La période décalée (négatif pour reculer).
    public func shifted(by delta: Int) -> RecapPeriod {
        switch kind {
        case .week:
            return RecapPeriod(.week, containing: start.adding(days: 7 * delta))
        case .month:
            let index = start.year * 12 + (start.month - 1) + delta
            return RecapPeriod(.month, containing: Self.firstDay(year: index / 12, month: index % 12 + 1))
        case .year:
            return RecapPeriod(.year, containing: Self.firstDay(year: start.year + delta, month: 1))
        }
    }

    public func contains(_ day: DayKey) -> Bool { day >= start && day <= end }

    public func isCurrent(today: DayKey) -> Bool { contains(today) }

    public func isFinished(today: DayKey) -> Bool { today > end }

    /// La période d'après, jamais au-delà de celle en cours.
    public func next(today: DayKey) -> RecapPeriod? {
        let next = shifted(by: 1)
        return next.start <= today ? next : nil
    }

    /// Les jours écoulés, aujourd'hui compris : 0 avant la période, tous ses jours après.
    public func elapsedDays(today: DayKey) -> Int {
        if today < start { return 0 }
        return DayMath.days(from: start, to: min(today, end)) + 1
    }

    /// Change de granularité en restant au même moment : la période en cours si celle-ci contient aujourd'hui,
    /// sinon celle de sa fin (décembre d'une année passée, la dernière semaine d'un mois passé).
    public func switched(to kind: ShareRecapPeriod, today: DayKey) -> RecapPeriod {
        RecapPeriod(kind, containing: min(end, today))
    }

    private static func firstDay(year: Int, month: Int) -> DayKey {
        // Toujours une date possible : le repli ne sert qu'à éviter un arrêt.
        DayKey(String(format: "%04d-%02d-01", year, month)) ?? DayKey(date: Date(timeIntervalSince1970: 0), timeZone: .current)
    }
}
