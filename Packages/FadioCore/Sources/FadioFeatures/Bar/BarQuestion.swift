import Foundation

/// Une question dont la réponse est déjà dans la journée. Pas d'IA : seulement des mots connus.
public enum BarQuestion: String, CaseIterable, Hashable, Sendable {
    case kcal, protein, carbs, fat, water, steps, weight, lastWorkout

    private static let topics: [String: BarQuestion] = {
        let words: [BarQuestion: [String]] = [
            .kcal: ["calorie", "calories", "kcal", "manger", "mange", "eat", "eaten"],
            .protein: ["proteine", "proteines", "protein", "proteins", "prot", "prots"],
            .carbs: ["glucide", "glucides", "carb", "carbs"],
            .fat: ["lipide", "lipides", "fat", "fats"],
            .water: ["eau", "boire", "bu", "hydratation", "water", "drink", "drunk", "hydration"],
            .steps: ["pas", "marche", "steps"],
            .weight: ["poids", "pese", "pesee", "weight", "weigh"],
            .lastWorkout: ["seance", "entrainement", "workout", "training"],
        ]
        var result: [String: BarQuestion] = [:]
        for (question, list) in words { for word in list { result[word] = question } }
        return result
    }()

    /// Les mots qui montrent qu'on demande quelque chose.
    private static let asking: Set<String> = [
        "reste", "restent", "restant", "restante", "restants", "restantes", "rester", "combien", "quel", "quelle", "quels", "quelles", "quand",
        "derniere", "dernier", "total", "objectif", "manque", "faut", "encore", "dois", "doit", "peux", "puis",
        "remaining", "left", "how", "much", "many", "what", "when", "last", "goal", "need", "can", "should",
    ]
    private static let small: Set<String> = [
        "il", "me", "m", "mes", "c", "quoi", "s", "t", "y", "en", "dans", "pour", "avoir", "que",
        "is", "do", "does", "have", "to", "are", "was", "my", "in", "for",
    ]
    /// Dits seuls, ces mots posent aussi la question (« protéines »). « Eau » seul note un verre.
    private static let alone: Set<String> = [
        "calories", "kcal", "proteines", "proteins", "glucides", "carbs", "lipides", "pas", "steps", "poids", "weight",
    ]

    public static func parse(_ raw: String) -> BarQuestion? {
        let tokens = BarParser.tokenize(BarParser.normalize(raw))
        let words = tokens.compactMap(\.word)
        guard !words.isEmpty, words.count == tokens.count else { return nil }
        let found = Set(words.compactMap { topics[$0] })
        guard found.count == 1, let question = found.first else { return nil }
        let rest = words.filter { topics[$0] == nil }
        let asks = rest.contains { asking.contains($0) }
        guard rest.allSatisfy({ asking.contains($0) || small.contains($0) || BarParser.fillerWords.contains($0) }) else { return nil }
        // « Séance » et « lancer la séance » démarrent : seule la dernière séance est une question.
        if question == .lastWorkout { return rest.contains { ["derniere", "last", "quand", "when"].contains($0) } ? question : nil }
        if asks || raw.contains("?") { return question }
        let core = words.filter { !small.contains($0) && !BarParser.fillerWords.contains($0) }
        return core.count == 1 && alone.contains(core[0]) ? question : nil
    }
}

/// La réponse, lue dans la journée affichée. Les chiffres sont ceux du serveur, comme sur les cartes.
public struct BarAnswer: Equatable, Sendable {
    public var question: BarQuestion
    public var day: DayKey?
    /// Ce qui est fait (mangé, bu, marché) ou la mesure (poids).
    public var done: Double?
    public var goal: Double?
    /// Ce qui reste, si un objectif existe.
    public var remaining: Double?
    /// La dernière séance.
    public var session: SessionRef?

    public init(question: BarQuestion, day: DayKey? = nil, done: Double? = nil, goal: Double? = nil, remaining: Double? = nil,
                session: SessionRef? = nil) {
        self.question = question
        self.day = day
        self.done = done
        self.goal = goal.flatMap { $0 > 0 ? $0 : nil }
        self.remaining = self.goal == nil ? nil : remaining.map { max($0, 0) }
        self.session = session
    }

    /// Le grand chiffre : ce qui reste, sinon ce qui est fait.
    public var headline: Double? { remaining ?? done }
    public var fraction: Double? {
        guard let goal, let done else { return nil }
        return min(max(done / goal, 0), 1)
    }
    public var isEmpty: Bool { headline == nil && session == nil }
}

public extension TodayModel {
    /// Répond avec la journée affichée. `weights` et `sessions` : l'historique, pour la dernière pesée et la dernière séance.
    func answer(_ question: BarQuestion, weights: [WeightPoint] = [], sessions: [WorkoutSession] = []) -> BarAnswer {
        let energy = ring?.started(isToday: isToday)
        func left(_ done: Double?, _ goal: Double?) -> Double? { goal.map { $0 - (done ?? 0) } }
        switch question {
        case .kcal:
            return BarAnswer(question: question, day: day, done: energy?.eaten, goal: energy?.goal,
                             remaining: energy?.remaining ?? left(energy?.eaten, energy?.goal))
        case .protein:
            return BarAnswer(question: question, day: day, done: energy?.proteinValue, goal: energy?.proteinGoal,
                             remaining: left(energy?.proteinValue, energy?.proteinGoal))
        case .carbs:
            return BarAnswer(question: question, day: day, done: energy?.carbsValue, goal: energy?.carbsGoal,
                             remaining: left(energy?.carbsValue, energy?.carbsGoal))
        case .fat:
            return BarAnswer(question: question, day: day, done: energy?.fatValue, goal: energy?.fatGoal,
                             remaining: left(energy?.fatValue, energy?.fatGoal))
        case .water:
            return BarAnswer(question: question, day: day, done: waterLiters, goal: hydrationGoal,
                             remaining: left(waterLiters, hydrationGoal))
        case .steps:
            // 0 pas veut dire « pas encore reçu » : on ne l'annonce pas comme un résultat.
            let steps = entry?.steps.flatMap { $0 > 0 ? $0 : nil }
            return BarAnswer(question: question, day: day, done: steps, goal: summary.value?.goals?.steps,
                             remaining: steps == nil ? nil : summary.value?.stepsRemaining)
        case .weight:
            if let weightKg { return BarAnswer(question: question, day: day, done: weightKg) }
            let last = weights.filter { $0.day <= day }.max { $0.day < $1.day }
            return BarAnswer(question: question, day: last?.day, done: last?.kg)
        case .lastWorkout:
            let last = sessions.filter { $0.statusValue == .completed && $0.entryDay != nil }
                .max { ($0.entryDay ?? day, $0.finishedAt ?? "") < ($1.entryDay ?? day, $1.finishedAt ?? "") }
            return BarAnswer(question: question, day: last?.entryDay, session: last.map { SessionRef(id: $0.id, name: $0.name) })
        }
    }
}
