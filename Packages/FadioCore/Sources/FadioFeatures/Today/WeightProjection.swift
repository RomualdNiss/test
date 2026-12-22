import Foundation

/// Une pesée.
public struct WeightPoint: Codable, Equatable, Identifiable, Sendable {
    public let day: DayKey
    public let kg: Double

    public init(day: DayKey, kg: Double) {
        self.day = day
        self.kg = kg
    }

    public var id: DayKey { day }

    /// Les pesées d'une liste de journées, triées.
    public static func from(entries: [DayEntry]) -> [WeightPoint] {
        var byDay: [DayKey: Double] = [:]
        for entry in entries {
            guard let day = entry.day, let kg = entry.weight, kg > 0 else { continue }
            byDay[day] = kg
        }
        return byDay.map { WeightPoint(day: $0.key, kg: $0.value) }.sorted { $0.day < $1.day }
    }
}

/// Nombre de jours entre deux dates (calendrier grégorien, sans fuseau : des jours civils).
public enum TodayDays {
    public static func between(_ from: DayKey, _ to: DayKey) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let a = calendar.date(from: DateComponents(year: from.year, month: from.month, day: from.day)),
              let b = calendar.date(from: DateComponents(year: to.year, month: to.month, day: to.day)) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

/// La tendance du poids : une droite des moindres carrés sur les pesées de la fenêtre (7 jours par défaut).
/// Rien de tel côté API : c'est un calcul d'affichage, refait à chaque lecture.
public struct WeightTrend: Equatable, Sendable {
    /// Variation par jour (kg, négatif = baisse).
    public let slopePerDay: Double
    /// La valeur de la tendance au dernier jour de la fenêtre (lissée : ignore l'eau et le sel).
    public let smoothed: Double
    /// La dernière pesée.
    public let latest: WeightPoint
    public let endDay: DayKey
    public let pointCount: Int

    public var slopePerWeek: Double { slopePerDay * 7 }

    /// Calcule la tendance des pesées des `window` derniers jours jusqu'à `end` inclus.
    /// Il faut au moins deux pesées espacées d'au moins deux jours.
    public static func compute(points: [WeightPoint], endingAt end: DayKey, window: Int = 7) -> WeightTrend? {
        let start = end.adding(days: -(window - 1))
        let inWindow = points.filter { $0.day >= start && $0.day <= end }.sorted { $0.day < $1.day }
        guard inWindow.count >= 2, let first = inWindow.first, let last = inWindow.last,
              TodayDays.between(first.day, last.day) >= 2 else { return nil }
        let xs = inWindow.map { Double(TodayDays.between(end, $0.day)) }
        let ys = inWindow.map(\.kg)
        let n = Double(xs.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var numerator = 0.0, denominator = 0.0
        for (x, y) in zip(xs, ys) {
            numerator += (x - meanX) * (y - meanY)
            denominator += (x - meanX) * (x - meanX)
        }
        guard denominator > 0 else { return nil }
        let slope = numerator / denominator
        // x = 0 au dernier jour de la fenêtre.
        let intercept = meanY - slope * meanX
        return WeightTrend(slopePerDay: slope, smoothed: intercept, latest: last, endDay: end, pointCount: inWindow.count)
    }

    /// La valeur de la tendance un jour donné (passé ou futur).
    public func value(on day: DayKey) -> Double {
        smoothed + slopePerDay * Double(TodayDays.between(endDay, day))
    }
}

/// Où mène la tendance, par rapport au poids visé.
public enum WeightProjection: Equatable, Sendable {
    /// Pas de poids visé dans le profil.
    case noTarget
    /// La tendance est déjà au poids visé (à 0,2 kg près).
    case reached
    /// Au rythme actuel, le poids visé sera atteint ce jour-là.
    case eta(DayKey, daysAway: Int)
    /// La tendance s'éloigne du poids visé.
    case wrongDirection
    /// Rythme trop faible (moins de 50 g par semaine) ou date à plus de deux ans.
    case tooSlow

    public static let tolerance = 0.2
    public static let maxDays = 730

    public static func project(_ trend: WeightTrend, target: Double?) -> WeightProjection {
        guard let target, target > 0 else { return .noTarget }
        let gap = target - trend.smoothed
        if abs(gap) <= tolerance { return .reached }
        if abs(trend.slopePerWeek) < 0.05 { return .tooSlow }
        guard (gap < 0) == (trend.slopePerDay < 0) else { return .wrongDirection }
        // La petite marge évite qu'une erreur d'arrondi (20,000…01 jours) ajoute un jour.
        let days = Int((gap / trend.slopePerDay - 1e-9).rounded(.up))
        guard days > 0, days <= maxDays else { return .tooSlow }
        return .eta(trend.endDay.adding(days: days), daysAway: days)
    }

    /// Le rythme hebdomadaire qu'il faudrait pour atteindre `target` le jour `by` (kg / semaine).
    public static func requiredWeeklyPace(from trend: WeightTrend, target: Double, by day: DayKey) -> Double? {
        let days = TodayDays.between(trend.endDay, day)
        guard days > 0 else { return nil }
        return (target - trend.smoothed) / Double(days) * 7
    }
}
