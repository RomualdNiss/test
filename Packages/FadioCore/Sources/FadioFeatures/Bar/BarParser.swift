import Foundation

/// Un jour de programme connu, pour reconnaître « push » ou « séance jambes » dans la barre.
public struct BarProgramDay: Equatable, Hashable, Sendable {
    public let routineId: String
    public let dayId: String
    /// Le nom du jour (« Push »), ou à défaut celui du programme.
    public let name: String
    public let routineName: String?

    public init(routineId: String, dayId: String, name: String, routineName: String? = nil) {
        self.routineId = routineId
        self.dayId = dayId
        self.name = name
        self.routineName = routineName
    }
}

/// Ce que la barre a compris d'une saisie.
public enum BarIntent: Equatable, Hashable, Sendable {
    /// De l'eau, en litres.
    case water(liters: Double)
    /// Une pesée, en kg.
    case weight(kg: Double)
    /// Des pas.
    case steps(Int)
    /// Démarrer la séance du jour (prévue s'il y en a une, sinon libre).
    case startWorkout
    /// Démarrer un jour de programme précis.
    case startProgramDay(BarProgramDay)
    /// Le sommeil de la nuit, en heures.
    case sleep(hours: Double)
    /// Commencer ou finir un jeûne.
    case startFast
    case endFast
    /// Le repas habituel d'un moment (proposé, jamais tapé).
    case usualMeal(slotKey: String, name: String, kcal: Double?)
    /// Un nombre seul : plusieurs lectures possibles, l'utilisateur choisit.
    case choose(number: Double, options: [BarIntent])
    /// Tout le reste : un aliment ou un repas en texte libre (recherche, puis analyse IA).
    case food(query: String)
    /// Rien de saisi.
    case empty
}

/// Le parseur local de la barre Fadio : chiffres, unités et mots-clés, en français et en anglais.
/// Rien ne part au serveur pour comprendre la saisie ; seul le texte libre ira à la recherche ou à l'IA.
public enum BarParser {
    /// Un verre d'eau.
    public static let glassLiters = 0.25
    /// Une bouteille d'eau.
    public static let bottleLiters = 0.5
    public static let weightRange: ClosedRange<Double> = 20...400
    /// Au-delà, ce n'est plus une prise d'eau plausible.
    public static let maxWaterLiters = 5.0
    public static let stepsRange: ClosedRange<Double> = 100...100_000
    public static let sleepRange: ClosedRange<Double> = 0.5...16

    private static let waterWords: Set<String> = ["eau", "water", "boire", "bu", "drink", "drank", "hydratation", "hydration"]
    private static let glassWords: Set<String> = ["verre", "verres", "glass", "glasses", "tasse", "tasses", "cup", "cups"]
    private static let bottleWords: Set<String> = ["bouteille", "bouteilles", "bottle", "bottles", "gourde", "gourdes"]
    private static let weightWords: Set<String> = ["poids", "pesee", "weight", "weigh", "pese", "peser", "balance"]
    private static let stepWords: Set<String> = ["pas", "steps", "step", "marche"]
    private static let workoutWords: Set<String> = ["seance", "workout", "entrainement", "training", "muscu", "sport", "go", "gym"]
    private static let sleepWords: Set<String> = ["dormi", "dormir", "dors", "sommeil", "nuit", "slept", "sleep"]
    private static let hourWords: Set<String> = ["h", "heure", "heures", "hour", "hours", "hr", "hrs"]
    private static let minuteWords: Set<String> = ["min", "mn", "minute", "minutes"]
    static let fillerWords: Set<String> = ["de", "d", "du", "des", "a", "j", "jai", "qu", "of", "i", "ai", "+", "un", "une", "la", "le", "l", "mon", "ma", "my", "start", "demarrer", "lancer", "commencer",
                                                   // Ce qu'on dit en dictant : « je pèse… », « j'ai fait… », « ce matin », « aujourd'hui ».
                                                   "je", "me", "suis", "est", "fais", "fait", "ce", "cet", "matin", "midi", "soir", "aujourd", "hui",
                                                   "aujourdhui", "maintenant", "today", "this", "morning", "im", "am", "did", "walked"]
    /// Les petits nombres dits en toutes lettres (la dictée écrit « deux verres »). « Un » reste un article.
    private static let numberWords: [String: Double] = ["deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7,
                                                        "huit": 8, "neuf": 9, "dix": 10, "two": 2, "three": 3, "four": 4, "five": 5]

    public static func parse(_ raw: String, programs: [BarProgramDay] = []) -> BarIntent {
        let text = normalize(raw)
        guard !text.isEmpty else { return .empty }
        let tokens = tokenize(text)
        guard !tokens.isEmpty else { return .empty }

        if let intent = fast(tokens) { return intent }
        if let intent = sleep(tokens) { return intent }
        if let intent = workout(tokens, programs: programs) { return intent }
        if let intent = water(tokens) { return intent }
        if let intent = weight(tokens) { return intent }
        if let intent = steps(tokens) { return intent }
        if let intent = bareNumber(tokens) { return intent }
        return .food(query: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: Lectures

    /// « Commencer un jeûne », « fin du jeûne ». Le mot seul ne suffit pas : on ne sait pas dans quel sens.
    private static func fast(_ tokens: [Token]) -> BarIntent? {
        let words = tokens.compactMap(\.word)
        guard words.count == tokens.count, words.contains(where: { ["jeune", "jeuner", "fast", "fasting"].contains($0) }) else { return nil }
        let starts: Set<String> = ["commencer", "commence", "demarrer", "demarre", "debut", "debuter", "lancer", "lance", "start", "begin"]
        let ends: Set<String> = ["fin", "finir", "fini", "arreter", "arrete", "stop", "end", "terminer", "termine", "rompre", "rompu", "casser", "break"]
        let known = words.allSatisfy { ["jeune", "jeuner", "fast", "fasting", "mes"].contains($0) || starts.contains($0) || ends.contains($0) || fillerWords.contains($0) }
        let isStart = words.contains { starts.contains($0) }, isEnd = words.contains { ends.contains($0) }
        guard known, isStart != isEnd else { return nil }
        return isStart ? .startFast : .endFast
    }

    /// « Dormi 7h30 », « 7 heures et demie de sommeil », « nuit 8 h ».
    private static func sleep(_ tokens: [Token]) -> BarIntent? {
        let words = tokens.compactMap(\.word), numbers = tokens.compactMap(\.number)
        guard words.contains(where: { sleepWords.contains($0) }), let first = numbers.first, numbers.count <= 2 else { return nil }
        let half = words.contains { ["demi", "demie", "half"].contains($0) }
        let extra: Set<String> = ["cette", "bien", "mal", "environ", "et", "demi", "demie", "half", "and", "last", "night", "for", "about", "pendant"]
        guard words.allSatisfy({ sleepWords.contains($0) || hourWords.contains($0) || minuteWords.contains($0) || extra.contains($0) || fillerWords.contains($0) }) else { return nil }
        let onlyMinutes = words.contains { minuteWords.contains($0) } && !words.contains { hourWords.contains($0) }
        var hours = onlyMinutes ? first / 60 : first
        if numbers.count == 2 {
            guard !onlyMinutes, !half, (0..<60).contains(numbers[1]) else { return nil }
            hours += numbers[1] / 60
        } else if half {
            hours += 0.5
        }
        guard sleepRange.contains(hours) else { return nil }
        return .sleep(hours: rounded(hours, places: 2))
    }

    private static func workout(_ tokens: [Token], programs: [BarProgramDay]) -> BarIntent? {
        let words = tokens.compactMap(\.word).filter { !fillerWords.contains($0) }
        guard tokens.allSatisfy({ $0.word != nil }) else { return nil }
        let rest = words.filter { !workoutWords.contains($0) }
        let hasWorkoutWord = words.contains { workoutWords.contains($0) }
        if !rest.isEmpty, let day = matchProgram(rest.joined(separator: " "), programs: programs) {
            return .startProgramDay(day)
        }
        if hasWorkoutWord && rest.isEmpty { return .startWorkout }
        return nil
    }

    /// Le jour de programme dont le nom (ou « programme jour ») correspond exactement à la saisie.
    static func matchProgram(_ phrase: String, programs: [BarProgramDay]) -> BarProgramDay? {
        let target = normalize(phrase)
        guard !target.isEmpty else { return nil }
        if let exact = programs.first(where: { normalize($0.name) == target }) { return exact }
        return programs.first { day in
            guard let routine = day.routineName else { return false }
            let full = normalize(routine + " " + day.name)
            return full == target || normalize(routine) == target && programs.filter { $0.routineId == day.routineId }.count == 1
        }
    }

    private static func water(_ tokens: [Token]) -> BarIntent? {
        let words = Set(tokens.compactMap(\.word))
        let numbers = tokens.compactMap(\.number)
        let unknown = tokens.compactMap(\.word).filter {
            !waterWords.contains($0) && !glassWords.contains($0) && !bottleWords.contains($0) && !fillerWords.contains($0)
                && volumeFactor($0) == nil && $0 != "demi" && $0 != "et" && $0 != "half"
        }
        guard unknown.isEmpty, numbers.count <= 1 else { return nil }
        // « 500 ml et un verre » : deux prises, pas une (voir `BarPhrase`). « Et » n'a ici de sens qu'avec « demi ».
        if words.contains("et"), !words.contains("demi") { return nil }
        // « un litre », « une bouteille » : un ; « un litre et demi » : 1,5 ; « un demi-litre » : 0,5.
        let saysOne = words.contains("un") || words.contains("une")
        var count = numbers.first ?? (saysOne ? 1 : nil)
        if words.contains("demi") || words.contains("half") {
            count = words.contains("et") ? (count ?? 1) + 0.5 : 0.5 * (numbers.first ?? 1)
        }

        // Unité explicite : 250 ml, 1,5 l, 33 cl.
        if let unitWord = tokens.compactMap(\.word).first(where: { volumeFactor($0) != nil }), let factor = volumeFactor(unitWord) {
            guard let count else { return nil }
            return validWater(count * factor)
        }
        if !words.isDisjoint(with: glassWords) {
            return validWater((count ?? 1) * glassLiters)
        }
        if !words.isDisjoint(with: bottleWords) {
            return validWater((count ?? 1) * bottleLiters)
        }
        if !words.isDisjoint(with: waterWords) {
            guard let count else { return .water(liters: glassLiters) }
            // « eau 500 » : des millilitres ; « eau 1,5 » : des litres.
            return validWater(count >= 20 ? count / 1000 : count)
        }
        return nil
    }

    private static func validWater(_ liters: Double) -> BarIntent? {
        guard liters > 0, liters <= maxWaterLiters else { return nil }
        return .water(liters: rounded(liters, places: 3))
    }

    private static func volumeFactor(_ word: String) -> Double? {
        switch word {
        case "ml", "millilitre", "millilitres", "milliliter", "milliliters": return 0.001
        case "cl", "centilitre", "centilitres": return 0.01
        case "dl", "decilitre", "decilitres": return 0.1
        case "l", "litre", "litres", "liter", "liters", "lt": return 1
        default: return nil
        }
    }

    private static func weight(_ tokens: [Token]) -> BarIntent? {
        let words = tokens.compactMap(\.word).filter { !fillerWords.contains($0) }
        let numbers = tokens.compactMap(\.number)
        guard numbers.count == 1, let value = numbers.first else { return nil }
        let hasUnit = words.contains { ["kg", "kgs", "kilo", "kilos", "kilogramme", "kilogrammes", "kilogram", "kilograms"].contains($0) }
        let hasWord = words.contains { weightWords.contains($0) }
        let unknown = words.filter {
            !weightWords.contains($0) && !["kg", "kgs", "kilo", "kilos", "kilogramme", "kilogrammes", "kilogram", "kilograms"].contains($0)
        }
        guard unknown.isEmpty, hasUnit || hasWord, weightRange.contains(value) else { return nil }
        return .weight(kg: rounded(value, places: 2))
    }

    private static func steps(_ tokens: [Token]) -> BarIntent? {
        let words = tokens.compactMap(\.word).filter { !fillerWords.contains($0) }
        let numbers = tokens.compactMap(\.number)
        guard numbers.count == 1, let value = numbers.first, words.contains(where: { stepWords.contains($0) }) else { return nil }
        guard words.allSatisfy({ stepWords.contains($0) }), stepsRange.contains(value) else { return nil }
        return .steps(Int(value.rounded()))
    }

    /// Un nombre seul : on propose chaque lecture plausible ; une seule lecture est appliquée directement.
    private static func bareNumber(_ tokens: [Token]) -> BarIntent? {
        let meaningful = tokens.filter { $0.word.map { !fillerWords.contains($0) } ?? true }
        guard meaningful.count == 1, let value = meaningful.first?.number, value > 0 else { return nil }
        var options: [BarIntent] = []
        let isInteger = value == value.rounded()
        if weightRange.contains(value) && (!isInteger || value <= 250) {
            options.append(.weight(kg: rounded(value, places: 2)))
        }
        if isInteger, (50...2000).contains(value) {
            options.append(.water(liters: value / 1000))
        } else if !isInteger, value > 0, value <= maxWaterLiters {
            options.append(.water(liters: rounded(value, places: 3)))
        }
        if isInteger, stepsRange.contains(value) {
            options.append(.steps(Int(value)))
        }
        switch options.count {
        case 0: return nil
        case 1: return options[0]
        default: return .choose(number: value, options: options)
        }
    }

    // MARK: Texte

    enum Token: Equatable {
        case word(String)
        case number(Double)

        var word: String? { if case .word(let w) = self { return w }; return nil }
        var number: Double? { if case .number(let n) = self { return n }; return nil }
    }

    /// Minuscules, sans accents, espaces simples.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Sépare nombres et mots : « 250ml » → 250, ml ; « 82,4kg » → 82.4, kg ; « +1 » → 1.
    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        var isNumber = false

        func flush() {
            guard !current.isEmpty else { return }
            if isNumber {
                let cleaned = current.replacingOccurrences(of: ",", with: ".")
                if let value = Double(cleaned) {
                    tokens.append(.number(value))
                } else {
                    tokens.append(.word(current))
                }
            } else if let value = numberWords[current] {
                tokens.append(.number(value))
            } else {
                tokens.append(.word(current))
            }
            current = ""
        }

        let chars = Array(text)
        for (index, ch) in chars.enumerated() {
            if ch.isNumber {
                if !isNumber { flush(); isNumber = true }
                current.append(ch)
            } else if (ch == "," || ch == ".") && isNumber && index + 1 < chars.count && chars[index + 1].isNumber
                        && !current.contains(where: { $0 == "," || $0 == "." }) {
                current.append(ch)
            } else if ch == " " && isNumber && index + 3 < chars.count && current.count <= 3
                        && chars[index + 1].isNumber && chars[index + 2].isNumber && chars[index + 3].isNumber
                        && (index + 4 == chars.count || !chars[index + 4].isNumber) {
                // « 10 000 pas » : espace des milliers.
                continue
            } else if ch.isLetter {
                if isNumber { flush(); isNumber = false }
                current.append(ch)
            } else {
                flush()
                isNumber = false
            }
        }
        flush()
        return tokens
    }

    static func rounded(_ value: Double, places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (value * factor).rounded() / factor
    }
}
