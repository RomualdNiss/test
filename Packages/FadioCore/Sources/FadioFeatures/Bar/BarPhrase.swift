import Foundation

/// Le moment de la journée dit avec le jour (« hier soir »).
public enum BarMoment: String, Hashable, Sendable {
    case morning, noon, evening
}

/// Une chose que Fadio s'apprête à noter, avec son jour.
public struct BarLine: Equatable, Identifiable, Sendable {
    /// Sa place dans la phrase.
    public let id: Int
    public var intent: BarIntent
    public var day: DayKey
    public var moment: BarMoment?

    public init(id: Int, intent: BarIntent, day: DayKey, moment: BarMoment? = nil) {
        self.id = id
        self.intent = intent
        self.day = day
        self.moment = moment
    }
}

/// Tout ce qu'une phrase demande de noter. `food` : ce qui reste à chercher dans les aliments.
public struct BarPlan: Equatable, Sendable {
    public var lines: [BarLine]
    public var food: String?
    public var foodDay: DayKey

    public init(lines: [BarLine], food: String? = nil, foodDay: DayKey) {
        self.lines = lines
        self.food = food
        self.foodDay = foodDay
    }
}

/// Ce qu'une phrase entière veut dire.
public enum BarReading: Equatable, Sendable {
    case empty
    case question(BarQuestion)
    /// Une ou plusieurs choses à noter, montrées avant de partir.
    case plan(BarPlan)
    /// Une séance à démarrer, un nombre à préciser ou un aliment à chercher.
    case single(BarIntent, day: DayKey)
}

/// Lit une phrase entière : le jour (« hier », « lundi »), plusieurs choses à la fois, les questions.
/// `BarParser` lit chaque morceau. Tout se passe sur l'iPhone.
public enum BarPhrase {
    public static func read(_ raw: String, programs: [BarProgramDay] = [], today: DayKey) -> BarReading {
        let phrase = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return .empty }
        if let question = BarQuestion.parse(phrase) { return .question(question) }

        // Un programme l'emporte : « Lundi » peut être le nom d'un de ses jours.
        let plain = BarParser.parse(phrase, programs: programs)
        switch plain {
        case .startWorkout, .startProgramDay: return .single(plain, day: today)
        default: break
        }

        let dated = date(words(phrase), today: today)
        let intent = BarParser.parse(dated.text)
        if isLoggable(intent) {
            return .plan(BarPlan(lines: [line(0, intent, dated, today: today)], foodDay: today))
        }
        if case .choose = intent { return .single(intent, day: dated.day ?? today) }
        if let plan = several(phrase, today: today) { return .plan(plan) }

        // « Banane hier » se cherche dans la journée d'hier. Un jour de la semaine reste dans la recherche : il peut
        // faire partie d'un nom.
        // « Séance hier » cherche aussi : une séance passée ne se démarre pas.
        if let day = dated.day, !dated.isWeekday, !dated.text.isEmpty {
            return .single(.food(query: dated.text), day: day)
        }
        return .single(.food(query: phrase), day: today)
    }

    /// Ce qui se note tout de suite, sans rien demander de plus.
    static func isLoggable(_ intent: BarIntent) -> Bool {
        switch intent {
        case .water, .weight, .steps, .sleep, .startFast, .endFast: return true
        default: return false
        }
    }

    // MARK: Plusieurs choses

    private static func several(_ phrase: String, today: DayKey) -> BarPlan? {
        let parts = words(separated(phrase))
        // « 82 kg et 500 ml » ; à défaut, sans rien pour séparer, comme le dit la dictée : « 82 kg 500 ml ».
        return plan(cut(parts), today: today, allowsFood: true) ?? plan(cutAtNumbers(parts), today: today, allowsFood: false)
    }

    private static func plan(_ segments: [[String]], today: DayKey, allowsFood: Bool) -> BarPlan? {
        guard segments.count > 1 else { return nil }
        var lines: [BarLine] = []
        var foods: [String] = []
        var foodDay: DayKey?
        // « Hier, 82 kg et 500 ml » : un jour dit en tête vaut pour la suite ; dit après, pour ce morceau seulement.
        var carried: Dated?
        for segment in segments {
            var dated = date(segment, today: today)
            if dated.day == nil, let carried {
                dated.day = carried.day
                dated.moment = carried.moment
            } else if dated.leads {
                carried = dated
            }
            guard !dated.text.isEmpty else { continue }
            let intent = BarParser.parse(dated.text)
            // Un nombre sans unité peut vouloir dire plusieurs choses : on ne devine pas au milieu d'une phrase.
            guard !isBareNumber(dated.text) else { return nil }
            if isLoggable(intent) {
                lines.append(line(lines.count, intent, dated, today: today))
            } else {
                guard allowsFood else { return nil }
                foods.append(dated.text)
                foodDay = foodDay ?? dated.day
            }
        }
        guard !lines.isEmpty, lines.count > 1 || !foods.isEmpty else { return nil }
        return BarPlan(lines: lines, food: foods.isEmpty ? nil : foods.joined(separator: " et "), foodDay: foodDay ?? today)
    }

    /// Un nombre sans rien qui dise ce que c'est. Le « l » qui suit un nombre est une unité (litre), pas l'article.
    private static func isBareNumber(_ text: String) -> Bool {
        let tokens = BarParser.tokenize(BarParser.normalize(text))
        return tokens.indices.allSatisfy { index in
            guard let word = tokens[index].word else { return true }
            if word == "l", index > 0, tokens[index - 1].number != nil { return false }
            return BarParser.fillerWords.contains(word)
        }
    }

    private static func line(_ id: Int, _ intent: BarIntent, _ dated: Dated, today: DayKey) -> BarLine {
        var day = dated.day ?? today
        var moment = dated.moment
        switch intent {
        case .sleep where dated.moment == .evening && day == today.adding(days: -1):
            // « Dormi 7 h hier soir » : c'est la nuit dernière, celle qui compte pour aujourd'hui.
            day = today
            moment = nil
        case .startFast, .endFast:
            // Le jeûne commence ou finit maintenant.
            day = today
            moment = nil
        default: break
        }
        return BarLine(id: id, intent: intent, day: day, moment: moment)
    }

    private static func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Virgules, points-virgules, « + » et « & » séparent comme « et » ; pas la virgule d'un nombre.
    private static func separated(_ text: String) -> String {
        let chars = Array(text)
        var result = ""
        for (index, char) in chars.enumerated() {
            let isDecimal = index > 0 && index + 1 < chars.count && chars[index - 1].isNumber && chars[index + 1].isNumber
            result += [",", ";", "+", "&", "\n"].contains(char) && !isDecimal ? " et " : String(char)
        }
        return result
    }

    private static func cut(_ words: [String]) -> [[String]] {
        var segments: [[String]] = [[]]
        for (index, word) in words.enumerated() {
            let isSeparator = ["et", "puis", "and", "then"].contains(BarParser.normalize(word))
            // « Un litre et demi » : une seule quantité.
            let joinsHalf = index + 1 < words.count && BarParser.normalize(words[index + 1]).hasPrefix("demi")
            if isSeparator && !joinsHalf {
                segments.append([])
            } else {
                segments[segments.count - 1].append(word)
            }
        }
        return segments.filter { !$0.isEmpty }
    }

    private static func cutAtNumbers(_ words: [String]) -> [[String]] {
        var segments: [[String]] = [[]]
        var hasNumber = false
        for (index, word) in words.enumerated() {
            let isNumber = word.first?.isNumber == true
            let digits = word.prefix { $0.isNumber }
            // « 10 000 pas » : l'espace des milliers ne sépare rien.
            let isThousands = index > 0 && digits.count == 3 && words[index - 1].count <= 3 && words[index - 1].allSatisfy(\.isNumber)
            if isNumber && hasNumber && !isThousands { segments.append([]) }
            hasNumber = hasNumber || isNumber
            segments[segments.count - 1].append(word)
        }
        return segments.filter { !$0.isEmpty }
    }

    // MARK: Jour

    struct Dated {
        var words: [String]
        var day: DayKey?
        var moment: BarMoment?
        var isWeekday = false
        /// Le jour est dit en premier.
        var leads = false

        /// Le texte sans le jour, ni ponctuation autour.
        var text: String {
            words.joined(separator: " ").trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:.!")))
        }
    }

    private static let weekdays: [String: Int] = [
        "lundi": 1, "mardi": 2, "mercredi": 3, "jeudi": 4, "vendredi": 5, "samedi": 6, "dimanche": 7,
        "monday": 1, "tuesday": 2, "wednesday": 3, "thursday": 4, "friday": 5, "saturday": 6, "sunday": 7,
    ]

    /// Sort le premier jour dit d'un morceau de phrase.
    static func date(_ words: [String], today: DayKey) -> Dated {
        let plain = words.map { BarParser.normalize($0).trimmingCharacters(in: CharacterSet(charactersIn: ",;:.!?")) }
        for index in plain.indices {
            var length = 1
            var isWeekday = false
            let day: DayKey
            switch plain[index] {
            case "avant" where index + 1 < plain.count && plain[index + 1] == "hier":
                day = today.adding(days: -2)
                length = 2
            case "avant-hier": day = today.adding(days: -2)
            case "hier", "yesterday": day = today.adding(days: -1)
            case "aujourd'hui", "today": day = today
            default:
                guard let weekday = weekdays[plain[index]] else { continue }
                // Le dernier passé : « jeudi », dit un jeudi, est celui de la semaine d'avant.
                let ago = (ReminderPlanner.isoWeekday(today) - weekday + 7) % 7
                day = today.adding(days: ago == 0 ? -7 : -ago)
                isWeekday = true
            }
            var next = index + length
            if isWeekday, next < plain.count, plain[next] == "dernier" { next += 1 }
            var moment: BarMoment?
            if next < plain.count {
                switch plain[next] {
                case "matin", "morning": moment = .morning
                case "midi", "noon": moment = .noon
                case "soir", "evening", "night": moment = .evening
                default: break
                }
                if moment != nil { next += 1 }
            }
            return Dated(words: Array(words[..<index]) + Array(words[next...]), day: day, moment: moment, isWeekday: isWeekday, leads: index == 0)
        }
        return Dated(words: words)
    }
}
