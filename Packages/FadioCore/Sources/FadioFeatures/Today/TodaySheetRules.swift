import Foundation

// Règles des feuilles d'Aujourd'hui restylées (eau, récupération). Sans SwiftUI : testées.

/// Le verre d'eau de la feuille Eau : remplissage, part de l'objectif, objectif atteint.
public struct WaterProgress: Equatable, Sendable {
    public let liters: Double
    public let goal: Double?

    /// Les deux ajouts mis en avant (250 et 500 ml) ; les autres préréglages restent en dessous.
    public static let featured: [Double] = [0.25, 0.5]
    public static var others: [Double] { WaterPresets.amounts.filter { !featured.contains($0) } }

    public init(liters: Double, goal: Double?) {
        self.liters = max(liters, 0)
        self.goal = goal.flatMap { $0 > 0 ? $0 : nil }
    }

    /// 0…1 pour remplir le verre (0 sans objectif).
    public var fraction: Double {
        guard let goal else { return 0 }
        return min(liters / goal, 1)
    }

    /// Part de l'objectif en pour cent, arrondie (peut dépasser 100).
    public var percent: Int? {
        guard let goal else { return nil }
        return Int((liters / goal * 100).rounded())
    }

    public var reached: Bool {
        guard let goal else { return false }
        return liters >= goal - 0.0001
    }

    /// Ce qu'il reste à boire (nil sans objectif ou une fois atteint).
    public var remaining: Double? {
        guard let goal, !reached else { return nil }
        return BarParser.rounded(goal - liters, places: 2)
    }
}

/// Une estimation de la forme du jour, tirée seulement de ce que l'utilisateur a noté (sans backend).
/// Sommeil (8 h = plein), qualité du sommeil, courbatures (inversées) et humeur, à parts égales.
/// La FC au repos et la VFC n'entrent pas : sans moyenne personnelle, elles ne disent rien seules.
public enum RecoveryReadiness: Equatable, Sendable {
    case good, fair, low

    public static let sleepTarget: Double = 8

    /// 0…1, ou nil si rien d'utile n'est noté.
    public static func score(_ values: RecoveryValues) -> Double? {
        var parts: [Double] = []
        if let hours = values.sleepHours { parts.append(min(max(hours / sleepTarget, 0), 1)) }
        if let quality = values.sleepQuality { parts.append(scaled(quality)) }
        if let soreness = values.soreness { parts.append(1 - scaled(soreness)) }
        if let mood = values.mood { parts.append(scaled(mood)) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0, +) / Double(parts.count)
    }

    /// Le score sur 100, arrondi.
    public static func points(_ values: RecoveryValues) -> Int? {
        score(values).map { Int(($0 * 100).rounded()) }
    }

    public static func level(_ values: RecoveryValues) -> RecoveryReadiness? {
        guard let score = score(values) else { return nil }
        if score >= 0.7 { return .good }
        if score >= 0.45 { return .fair }
        return .low
    }

    /// Une échelle 1…5 ramenée à 0…1.
    private static func scaled(_ value: Double) -> Double {
        let low = RecoveryValues.scale.lowerBound
        let high = RecoveryValues.scale.upperBound
        return min(max((value - low) / (high - low), 0), 1)
    }
}
