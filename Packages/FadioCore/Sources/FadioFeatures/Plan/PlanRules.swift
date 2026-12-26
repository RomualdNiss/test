import Foundation

/// Les bornes et les garde-fous du plan, les mêmes à l'inscription et dans les réglages. Le serveur les
/// vérifie aussi (`goalPlan.js`) : ici, ils servent à répondre tout de suite, sans attendre le réseau.
public enum PlanRules {
    public static let heightRange: ClosedRange<Int> = 120...230
    public static let weightRange: ClosedRange<Double> = 30...300
    public static let sessionsRange: ClosedRange<Int> = 0...14
    /// Le serveur refuse un objectif sous 1 000 pas.
    public static let stepRange: ClosedRange<Int> = 1_000...40_000
    public static let minimumAge = 13
    public static let adultAge = 18
    /// Le seuil de la maigreur (OMS).
    public static let minimumBMI = 18.5
    /// Les rythmes proposés (kg par semaine) : tranquille, puis soutenu.
    public static let paces: [Double] = [0.25, 0.5]
    /// Au-dessus de cet IMC, un poids visé en prise demande beaucoup de muscle : on prévient, sans bloquer.
    public static let highBMI = 30.0

    /// Le rythme le plus rapide accepté : 1 % du poids par semaine en perte (1 kg au plus), 0,5 kg en prise.
    public static func maximumWeeklyKg(goal: GoalType, currentKg: Double?) -> Double {
        guard goal != .gain else { return 0.5 }
        guard let currentKg, currentKg > 0 else { return 1 }
        // Arrondi aux 50 g du dessus, comme le serveur : la limite ne bouge pas à chaque pesée.
        return min(1, (currentKg * 0.2 - 1e-6).rounded(.up) / 20)
    }

    /// Le jour le plus proche où le poids visé peut être atteint sans dépasser ce rythme.
    public static func earliestTargetDay(goal: GoalType, targetKg: Double, currentKg: Double?, today: DayKey) -> DayKey? {
        guard goal != .maintain, let currentKg, targetKg != currentKg else { return nil }
        let weeks = abs(targetKg - currentKg) / maximumWeeklyKg(goal: goal, currentKg: currentKg)
        return today.adding(days: Int((weeks * 7 - 1e-6).rounded(.up)))
    }

    public static func isHighTarget(goal: GoalType, targetKg: Double, heightCm: Double?) -> Bool {
        guard goal == .gain, let heightCm, heightCm > 0 else { return false }
        let meters = heightCm / 100
        return targetKg > highBMI * meters * meters
    }

    /// Le poids le plus bas qu'on accepte de viser, au demi-kilo du dessus : 1,65 m → 50,5 kg.
    public static func minimumTargetKg(heightCm: Double?) -> Double? {
        guard let heightCm, heightCm > 0 else { return nil }
        let meters = heightCm / 100
        return (minimumBMI * meters * meters * 2).rounded(.up) / 2
    }

    public static func age(birthDate: DayKey, today: DayKey) -> Int {
        let hadBirthday = (today.month, today.day) >= (birthDate.month, birthDate.day)
        return today.year - birthDate.year - (hadBirthday ? 0 : 1)
    }

    public static func isMinor(birthDate: DayKey?, today: DayKey) -> Bool {
        guard let birthDate else { return false }
        return age(birthDate: birthDate, today: today) < adultAge
    }

    /// Les jours de naissance acceptés : de 13 à 100 ans.
    public static func birthDateRange(today: DayKey) -> ClosedRange<DayKey> {
        // Le 1er du mois évite un 29 février qui n'existe pas toutes les années.
        let oldest = DayKey(String(format: "%04d-01-01", today.year - 100)) ?? today
        let youngest = DayKey(String(format: "%04d-%02d-%02d", today.year - minimumAge, today.month, today.day))
            ?? DayKey(String(format: "%04d-%02d-28", today.year - minimumAge, today.month)) ?? today
        return oldest...youngest
    }

    /// Faux quand le poids actuel est déjà au plus bas conseillé : il n'y a rien à perdre.
    public static func hasRoomToLose(currentKg: Double?, heightCm: Double?) -> Bool {
        guard let currentKg, let minimum = minimumTargetKg(heightCm: heightCm) else { return true }
        return currentKg > minimum
    }

    /// Ce qui ne va pas avec un poids visé, avant de demander le plan au serveur.
    public enum TargetProblem: Equatable, Sendable {
        /// Perdre vers un poids plus haut, ou prendre vers un poids plus bas.
        case wrongSide
        case tooLow(minimumKg: Double)
        case outOfRange
    }

    public static func targetProblem(goal: GoalType, targetKg: Double, currentKg: Double?, heightCm: Double?) -> TargetProblem? {
        guard goal != .maintain else { return nil }
        guard weightRange.contains(targetKg) else { return .outOfRange }
        if let currentKg {
            if goal == .lose, targetKg >= currentKg { return .wrongSide }
            if goal == .gain, targetKg <= currentKg { return .wrongSide }
        }
        if goal == .lose, let minimum = minimumTargetKg(heightCm: heightCm), targetKg < minimum {
            return .tooLow(minimumKg: minimum)
        }
        return nil
    }

    /// Où ouvrir la roulette du poids visé quand rien n'est encore choisi : à 5 % du poids actuel, dans le
    /// bon sens et jamais sous le minimum. Ce n'est qu'un point de départ, il faut encore le valider.
    public static func startingTargetKg(goal: GoalType, currentKg: Double, heightCm: Double?) -> Double {
        switch goal {
        case .maintain: return currentKg
        case .gain: return min(weightRange.upperBound, (currentKg * 1.05).rounded())
        case .lose:
            let wanted = (currentKg * 0.95).rounded()
            guard let minimum = minimumTargetKg(heightCm: heightCm) else { return wanted }
            return max(wanted, min(minimum, currentKg))
        }
    }
}

/// Un nombre saisi au clavier : « 62,5 », « 62.5 » ou « 8 000 ».
public enum TypedNumber {
    public static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { !$0.isWhitespace && $0 != "\u{202F}" && $0 != "\u{00A0}" }.replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Au dixième, dans les bornes ; `nil` si le nombre n'y tient pas.
    public static func tenths(_ text: String, in range: ClosedRange<Double>) -> Double? {
        guard let value = parse(text) else { return nil }
        let rounded = (value * 10).rounded() / 10
        return range.contains(rounded) ? rounded : nil
    }

    public static func whole(_ text: String, in range: ClosedRange<Int>) -> Int? {
        guard let value = parse(text), value < 1_000_000 else { return nil }
        let rounded = Int(value.rounded())
        return range.contains(rounded) ? rounded : nil
    }
}

/// Un poids sur deux roues : les kilos à gauche, le dixième à droite (62 | ,0).
public struct TenthsWheel: Equatable, Sendable {
    public let wholes: [Int]
    public private(set) var wholeIndex: Int
    public private(set) var tenth: Int

    public init(value: Double, range: ClosedRange<Double>) {
        let low = Int(range.lowerBound.rounded(.up)), high = Int(range.upperBound.rounded(.down))
        wholes = Array(low...max(low, high))
        let bounded = min(max(value, range.lowerBound), range.upperBound)
        let tenths = Int((bounded * 10).rounded())
        wholeIndex = min(max(tenths / 10 - low, 0), wholes.count - 1)
        tenth = tenths % 10
    }

    public var value: Double { Double(wholes[wholeIndex] * 10 + tenth) / 10 }

    public mutating func select(wholeIndex index: Int) { wholeIndex = min(max(index, 0), wholes.count - 1) }
    public mutating func select(tenth value: Int) { tenth = min(max(value, 0), 9) }
}

/// Le pseudo : 3 à 20 caractères, minuscules, chiffres et « _ » (la règle du serveur).
public enum UsernameRules {
    public static let lengthRange = 3...20

    public static func isValid(_ name: String) -> Bool {
        lengthRange.contains(name.count) && name.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_"
        }
    }

    /// Ce que devient la frappe : minuscules, sans accents ni « @ » ; espaces, points et tirets en « _ ».
    public static func normalized(_ text: String) -> String {
        var result = ""
        for scalar in plain(text).unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" {
                result.unicodeScalars.append(scalar)
            } else if scalar == " " || scalar == "." || scalar == "-" {
                result.append("_")
            }
        }
        return String(result.prefix(lengthRange.upperBound))
    }

    /// Un pseudo proposé d'après le prénom ; `number` départage quand il est déjà pris.
    public static func suggestion(firstName: String, number: Int? = nil) -> String {
        let suffix = number.map(String.init) ?? ""
        var base = normalized(firstName.trimmingCharacters(in: .whitespacesAndNewlines))
        while base.hasSuffix("_") { base.removeLast() }
        guard !base.isEmpty else { return "" }
        base = String(base.prefix(lengthRange.upperBound - suffix.count)) + suffix
        while base.count < lengthRange.lowerBound { base += "_" }
        return base
    }

    private static func plain(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
            .decomposedStringWithCanonicalMapping
    }
}

/// La moyenne de pas de Santé.
public enum StepAverage {
    /// Sur les jours complets qui ont des pas (aujourd'hui n'est pas fini), à la centaine. `nil` sous 3 jours :
    /// ce ne serait pas une habitude.
    public static func compute(_ steps: [DayKey: Double], today: DayKey) -> Int? {
        let days = steps.filter { $0.key < today && $0.value > 0 }.map(\.value)
        guard days.count >= 3 else { return nil }
        return Int((days.reduce(0, +) / Double(days.count) / 100).rounded()) * 100
    }
}
