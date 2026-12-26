import Foundation

/// La recherche d'exercices, avec les mêmes règles que la webapp (`trainingUtils.js`) : mot à mot, sans accents,
/// sans pluriel, avec le jargon de la salle et une petite faute de frappe tolérée. Les meilleurs d'abord.
public enum ExerciseSearch {
    /// Ce qui se cherche dans un exercice, préparé une seule fois.
    public struct Entry: Sendable {
        /// Les noms (surnom, français, anglais, clé) et tous les textes, normalisés.
        let names: [String]
        let texts: [String]
        let nameWords: [String]
        let otherWords: [String]
        let sortName: String

        public init(_ exercise: Exercise) {
            names = [exercise.label, exercise.name, exercise.nameEn, exercise.key].compactMap { $0 }.map(ExerciseSearch.normalize).filter { !$0.isEmpty }
            let others = ([exercise.equipment, exercise.primaryMuscle, exercise.target, exercise.bodyPart].compactMap { $0 } + (exercise.primaryMuscles ?? []))
                .map(ExerciseSearch.normalize).filter { !$0.isEmpty }
            texts = names + others
            nameWords = names.flatMap(ExerciseSearch.words)
            otherWords = others.flatMap(ExerciseSearch.words)
            sortName = ExerciseSearch.normalize(exercise.displayName ?? "")
        }
    }

    /// Une requête prête à être comparée.
    public struct Query: Sendable {
        let phrase: String
        let tokens: [String]

        public init(_ text: String) {
            phrase = ExerciseSearch.normalize(text)
            let all = ExerciseSearch.words(phrase)
            let kept = all.filter { !ExerciseSearch.stopwords.contains($0) }
            tokens = kept.isEmpty ? all : kept
        }

        public var isEmpty: Bool { phrase.isEmpty }
    }

    /// Les exercices trouvés, du plus proche au moins proche ; à égalité, les plus faits (`uses`), puis par nom.
    public static func rank(_ exercises: [Exercise], query: Query, limit: Int? = nil, uses: (Exercise) -> Int = { _ in 0 },
                            prepared: (Exercise) -> Entry) -> [Exercise] {
        var found: [(exercise: Exercise, score: Int, uses: Int, name: String)] = []
        for exercise in exercises {
            let entry = prepared(exercise)
            guard let points = score(entry, query) else { continue }
            found.append((exercise: exercise, score: points, uses: uses(exercise), name: entry.sortName))
        }
        found.sort { a, b in
            if a.score != b.score { return a.score < b.score }
            return a.uses == b.uses ? a.name < b.name : a.uses > b.uses
        }
        let result = found.map { $0.exercise }
        return limit.map { Array(result.prefix($0)) } ?? result
    }

    /// Plus c'est bas, mieux c'est ; nil : ne correspond pas.
    static func score(_ entry: Entry, _ query: Query) -> Int? {
        guard !query.isEmpty else { return nil }
        var best = Int.max
        for name in entry.names {
            if name == query.phrase { return 0 }
            if name.hasPrefix(query.phrase) {
                best = min(best, 8)
            } else if let range = name.range(of: query.phrase) {
                best = min(best, 24 + name.distance(from: name.startIndex, to: range.lowerBound))
            }
        }
        if query.tokens.count > 1, entry.names.contains(where: { name in query.tokens.allSatisfy { name.contains($0) } }) {
            best = min(best, 18)
        }
        if best < 30 { return best }
        // Une expression entière du jargon : « pull ups » trouve « Traction ».
        if query.tokens.count > 1, (synonyms[query.phrase] ?? []).contains(where: { has($0, in: entry) }) { best = min(best, 62) }
        // Chaque mot doit trouver sa place : le score suit le moins bien placé.
        var worst = 0
        for token in query.tokens {
            guard let place = level(of: token, in: entry) else { return best == Int.max ? nil : best }
            worst = max(worst, place)
        }
        return min(best, 30 + 8 * worst)
    }

    /// Vrai si l'exercice répond vraiment : chaque mot commence un mot du nom, du muscle ou du matériel, ou en est un
    /// synonyme. Des lettres au milieu d'un mot (« riz » dans « horizontal ») ou une faute de frappe ne suffisent pas.
    static func isClose(_ entry: Entry, _ query: Query) -> Bool {
        guard !query.isEmpty else { return false }
        if query.tokens.count > 1, (synonyms[query.phrase] ?? []).contains(where: { has($0, in: entry) }) { return true }
        return query.tokens.allSatisfy { token in
            guard let place = level(of: token, in: entry) else { return false }
            return place <= 2 || place == 4
        }
    }

    private static func level(of token: String, in entry: Entry) -> Int? {
        if entry.nameWords.contains(where: { $0.hasPrefix(token) }) { return 1 }
        if entry.otherWords.contains(where: { $0.hasPrefix(token) }) { return 2 }
        if token.count >= 3, entry.texts.contains(where: { $0.contains(token) }) { return 3 }
        if (synonyms[token] ?? []).contains(where: { has($0, in: entry) }) { return 4 }
        let budget = token.count >= 9 ? 2 : token.count >= 5 ? 1 : 0
        if budget > 0, entry.nameWords.contains(where: { isClose(token, $0, max: budget) }) { return 5 }
        return nil
    }

    /// Un terme du jargon : une expression se cherche telle quelle, un mot au début d'un mot.
    private static func has(_ term: String, in entry: Entry) -> Bool {
        if term.contains(" ") { return entry.texts.contains { $0.contains(term) } }
        return entry.nameWords.contains { $0.hasPrefix(term) } || entry.otherWords.contains { $0.hasPrefix(term) }
    }

    // MARK: Texte

    static let stopwords: Set<String> = [
        "a", "au", "aux", "de", "des", "du", "d", "l", "la", "le", "les", "en", "et", "un", "une", "sur", "avec",
        "the", "of", "on", "with", "and", "to", "in",
    ]

    /// Minuscules, sans accents ni ponctuation, chaque mot long au singulier (« tractions » = « traction »).
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "œ", with: "oe")
        let plain = folded.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 48...57, 97...122: return Character(scalar)
            default: return " "
            }
        }
        return String(plain).split(separator: " ").map { singular(String($0)) }.joined(separator: " ")
    }

    /// Les mots courts gardent leur « s » : « lats » n'est pas « lateral ».
    private static func singular(_ word: String) -> String {
        word.count > 4 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    static func words(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }

    /// À `max` fautes près : lettre en trop, oubliée, changée, ou deux voisines inversées.
    static func isClose(_ lhs: String, _ rhs: String, max budget: Int) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard !a.isEmpty, !b.isEmpty, abs(a.count - b.count) <= budget else { return false }
        var beforeLast: [Int] = []
        var last = Array(0...b.count)
        for i in 1...a.count {
            var row = Array(repeating: 0, count: b.count + 1)
            row[0] = i
            for j in 1...b.count {
                var value = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { value = min(value, beforeLast[j - 2] + 1) }
                row[j] = value
            }
            if (row.min() ?? 0) > budget { return false }
            beforeLast = last
            last = row
        }
        return last[b.count] <= budget
    }

    // MARK: Jargon

    /// Les groupes de la webapp (`exerciseSynonyms.js`) : un mot d'un groupe cherche aussi les autres.
    static let groups: [[String]] = [
        ["écarté", "écartés", "fly", "flye", "flyes", "flys", "flies", "butterfly", "pec deck", "pecdeck", "peck deck", "chest fly"],
        ["pec", "pecs", "pectoraux", "pectoral", "pectoralis", "chest", "poitrine"],
        ["dc", "développé couché", "bench press"],
        ["di", "développé incliné", "incline bench press", "incline press"],
        ["pompe", "pompes", "push up", "push ups", "pushup", "pushups"],
        ["dips", "dip", "répulsion", "répulsions"],
        ["sdt", "soulevé de terre", "deadlift", "dead lift"],
        ["rdl", "soulevé de terre roumain", "romanian deadlift", "roumain", "romanian"],
        ["dm", "développé militaire", "military press", "overhead press", "ohp", "shoulder press", "développé épaules"],
        ["tirage", "tirages", "row", "rows", "rowing", "pulldown", "pull down"],
        ["traction", "tractions", "pull up", "pull ups", "pullup", "pullups", "chin up", "chinup", "chin ups"],
        ["oiseau", "rear delt", "reverse fly", "écarté arrière", "rear fly", "bent over fly"],
        ["élévation latérale", "élévations latérales", "lateral raise", "lateral raises", "side raise"],
        ["face pull", "tirage visage", "tirage au visage"],
        ["épaule", "épaules", "shoulder", "shoulders", "deltoïde", "deltoïdes", "deltoid", "delts", "delto"],
        ["dos", "back", "dorsaux", "dorsal", "lats", "grand dorsal", "latissimus"],
        ["trapèze", "trapèzes", "traps", "trapezius"],
        ["biceps", "bicep"],
        ["triceps", "tricep"],
        ["curl marteau", "hammer curl"],
        ["skull crusher", "skullcrusher", "barre au front"],
        ["fente", "fentes", "lunge", "lunges"],
        ["mollet", "mollets", "calf", "calves"],
        ["jambe", "jambes", "leg", "legs", "cuisse", "cuisses", "quadriceps", "quads", "quad"],
        ["ischio", "ischios", "ischio-jambiers", "hamstring", "hamstrings"],
        ["fessier", "fessiers", "glute", "glutes", "gluteus"],
        ["hip thrust", "relevé de bassin", "glute bridge", "pont fessier"],
        ["presse", "leg press", "presse à cuisses"],
        ["leg extension", "extension des jambes", "extension jambes"],
        ["leg curl", "curl ischio", "flexion des jambes"],
        ["bulgare", "bulgarian"],
        ["abdos", "abdominaux", "abs", "abdominal", "abdominals", "core"],
        ["gainage", "planche", "plank"],
        ["grimpeur", "mountain climber", "mountain climbers"],
        ["élastique", "élastiques", "elastic", "band", "bands", "bande", "resistance band", "bande élastique"],
        ["haltère", "haltères", "dumbbell", "dumbbells", "db"],
        ["barre", "barbell", "bb"],
        ["poulie", "poulies", "cable", "cables"],
        ["machine", "lever", "leverage machine"],
        ["kettlebell", "kb"],
        ["un bras", "one arm", "single arm", "unilatéral"],
        ["une jambe", "one leg", "single leg"],
        ["rameur", "rower", "rowing machine"],
        ["vélo", "bike", "cycling", "cyclisme"],
        ["course", "running", "run", "tapis", "treadmill", "jogging"],
        ["corde à sauter", "jump rope", "corde"],
        ["burpee", "burpees"],
    ]

    static let synonyms: [String: [String]] = {
        var result: [String: [String]] = [:]
        for group in groups {
            let terms = Set(group.map(normalize))
            for term in terms { result[term] = terms.subtracting([term]).sorted() }
        }
        return result
    }()
}
