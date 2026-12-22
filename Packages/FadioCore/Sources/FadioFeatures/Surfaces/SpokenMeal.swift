import Foundation

/// Un aliment dit à voix haute : « 150 g de skyr », « une banane », « deux tranches de pain ».
struct SpokenFood: Equatable, Sendable {
    /// Le poids dit, en grammes (un millilitre compte pour un gramme).
    var grams: Double?
    /// Le nombre de portions dit (« deux »), sans poids.
    var count: Double?
    /// La portion nommée (« tranche »).
    var portion: String?
    /// Les mots du nom, sans accents ni articles.
    var words: [String]

    private static let separators: Set<String> = ["et", "avec", "puis", "plus", "and", "with"]
    private static let articles: Set<String> = ["de", "du", "des", "d", "la", "le", "les", "l", "au", "aux", "a", "of", "the", "some", "mon", "ma", "mes"]
    private static let units: [String: Double] = ["g": 1, "gr": 1, "gramme": 1, "grammes": 1, "gram": 1, "grams": 1,
                                                  "kg": 1_000, "kilo": 1_000, "kilos": 1_000, "ml": 1, "millilitre": 1, "millilitres": 1,
                                                  "cl": 10, "centilitre": 10, "centilitres": 10, "l": 1_000, "litre": 1_000, "litres": 1_000]
    private static let portions: Set<String> = ["portion", "part", "tranche", "bol", "pot", "verre", "tasse", "assiette", "cuillere", "cuilleree",
                                                "carre", "poignee", "boite", "sachet", "slice", "bowl", "cup", "glass", "serving", "spoon", "piece"]

    /// Découpe la phrase en aliments.
    static func parse(_ text: String) -> [SpokenFood] {
        // Une virgule entre deux chiffres est décimale ; les autres séparent.
        var prepared = ""
        let chars = Array(text.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe"))
        for (index, char) in chars.enumerated() {
            let isDecimal = index > 0 && index + 1 < chars.count && chars[index - 1].isNumber && chars[index + 1].isNumber
            prepared += (char == "," || char == ";" || char == "+" || char == "&" || char == "\n") && !isDecimal ? " et " : String(char)
        }
        var foods: [SpokenFood] = []
        var current: [BarParser.Token] = []
        for token in BarParser.tokenize(BarParser.normalize(prepared)) + [.word("et")] {
            if let word = token.word, separators.contains(word) {
                if let item = read(current) { foods.append(item) }
                current = []
            } else {
                current.append(token)
            }
        }
        return foods
    }

    private static func read(_ tokens: [BarParser.Token]) -> SpokenFood? {
        var result = SpokenFood(words: [])
        var rest = tokens[...]
        // « Skyr 150 g », dit dans l'autre sens : le poids est à la fin.
        if rest.count >= 3, rest.first?.number == nil, let factor = units[rest.last?.word ?? ""], let number = rest[rest.endIndex - 2].number {
            result.grams = number * factor
            rest = rest.dropLast(2)
        }
        // « J'ai mangé une banane » : l'article indéfini annonce une portion.
        if result.grams == nil, let index = rest.firstIndex(where: { $0.number != nil || $0.word == "un" || $0.word == "une" || $0.word == "an" }),
           rest[..<index].allSatisfy({ ["j", "ai", "mange", "bu", "pris", "ajoute", "note", "i", "ate", "had"].contains($0.word ?? "") }) {
            let number = rest[index].number ?? 1
            rest = rest[(index + 1)...]
            if let unit = rest.first?.word, let factor = units[unit] {
                result.grams = number * factor
                rest = rest.dropFirst()
            } else {
                result.count = number
                if let word = rest.first?.word, rest.count > 1, portions.contains(singular(word)) {
                    result.portion = singular(word)
                    rest = rest.dropFirst()
                }
            }
        }
        result.words = rest.compactMap { token in
            guard let word = token.word else { return token.number.map { String(format: "%g", $0) } }
            return articles.contains(word) || ["j", "ai", "mange", "bu", "pris"].contains(word) ? nil : word
        }
        return result.words.isEmpty ? nil : result
    }

    /// Le singulier approché, pour comparer « bananes » et « banane ».
    static func singular(_ word: String) -> String {
        word.count > 3 && (word.hasSuffix("s") || word.hasSuffix("x")) ? String(word.dropLast()) : word
    }

    static func nameWords(_ name: String) -> [String] {
        let clean = name.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe")
        return BarParser.tokenize(BarParser.normalize(clean)).compactMap { token in
            guard let word = token.word else { return token.number.map { String(format: "%g", $0) } }
            return articles.contains(word) ? nil : singular(word)
        }
    }

    /// Le meilleur aliment : tous les mots dits sont dans son nom, et son nom en a le moins en plus.
    func best(in foods: [Food]) -> Food? {
        let spoken = Set(words.map(Self.singular))
        var best: (food: Food, extra: Int)?
        for food in foods {
            let name = Set(Self.nameWords(food.name + " " + (food.brand ?? "")))
            guard spoken.isSubset(of: name) else { continue }
            let extra = Set(Self.nameWords(food.name)).subtracting(spoken).count
            if best == nil || extra < best!.extra { best = (food, extra) }
        }
        return best?.food
    }

    /// Le poids à compter ; nil si rien ne permet de le savoir (« un gâteau » sans portion connue).
    func amount(of food: Food, lastGrams: Double?) -> (grams: Double, quantity: Double?, unit: String?)? {
        if let grams { return grams > 0 ? (grams, grams, nil) : nil }
        let named = portion.flatMap { wanted in food.suggestedPortions.first { Self.nameWords($0.label).contains(wanted) } }
        if portion != nil, named == nil { return nil }
        if let count {
            guard count > 0, let unit = named ?? food.suggestedPortions.first, unit.grams > 0 else {
                // « Une » banane sans portion sur la fiche : comme la dernière fois.
                guard count == 1, let lastGrams, lastGrams > 0 else { return nil }
                return (lastGrams, lastGrams, nil)
            }
            return (unit.grams(quantity: count), count, unit.label)
        }
        if let lastGrams, lastGrams > 0 { return (lastGrams, lastGrams, nil) }
        guard let unit = food.suggestedPortions.first, unit.grams > 0 else { return nil }
        return (unit.grams, 1, unit.label)
    }
}

/// Un repas compris par Siri, à faire confirmer avant de l'ajouter.
public struct SpokenMeal: Sendable {
    public struct Line: Equatable, Sendable {
        public var name: String
        public var grams: Double
    }

    public var lines: [Line]
    /// Le total estimé ; nil si un aliment ne dit pas ses calories.
    public var kcal: Double?
    public var sources: [NutritionWrites.ItemSource]
}

public enum SpokenMealError: Error, Equatable, Sendable {
    /// Rien, ou pas tout : les aliments pas reconnus.
    case notUnderstood([String])
}

/// Comprend un repas dicté. D'abord avec les aliments déjà mangés (immédiat, marche hors ligne) ; sinon avec
/// l'analyse de texte du serveur ; sinon, sans clé d'analyse, avec le catalogue.
public enum SpokenMealReader {
    public static func read(_ text: String, context: FadioContext) async throws -> SpokenMeal {
        let foods = SpokenFood.parse(text)
        guard !foods.isEmpty else { throw SpokenMealError.notUnderstood([]) }
        let list: Fresh<LenientList<FoodHistoryItem>>? = try? await context.reader.fetch(Endpoints.foodHistory(sort: .frequent, limit: 50))
        let history = list?.value.items ?? []
        var found = foods.map { match($0, history: history) }
        if !found.contains(where: { $0 == nil }) { return meal(found.compactMap { $0 }) }

        if let parsed: ParsedMeal = try? await context.reader.fetchLive(Endpoints.parseMeal(.text(text))) {
            let editor = ParsedMealEditor(parsed: parsed)
            if editor.canSave {
                let items = editor.includedItems
                let kcal = items.allSatisfy { $0.kcal != nil } ? editor.estimatedKcal : nil
                return SpokenMeal(lines: items.map { .init(name: $0.name, grams: $0.grams ?? 0) }, kcal: kcal, sources: editor.sources)
            }
        }
        for index in foods.indices where found[index] == nil {
            let query = foods[index].words.joined(separator: " ")
            guard let result: FoodSearchResult = try? await context.reader.fetchLive(Endpoints.searchFoods(query, limit: 20)),
                  let food = foods[index].best(in: result.foods), let amount = foods[index].amount(of: food, lastGrams: nil) else { continue }
            found[index] = Match(food: food, grams: amount.grams, quantity: amount.quantity, unit: amount.unit)
        }
        let missing = zip(foods, found).filter { $0.1 == nil }.map { $0.0.words.joined(separator: " ") }
        guard missing.isEmpty else { throw SpokenMealError.notUnderstood(missing) }
        return meal(found.compactMap { $0 })
    }

    struct Match: Equatable {
        var food: Food
        var grams: Double
        var quantity: Double?
        var unit: String?
    }

    static func match(_ spoken: SpokenFood, history: [FoodHistoryItem]) -> Match? {
        guard let food = spoken.best(in: history.map(\.food)) else { return nil }
        let last = history.first { $0.food.stableKey == food.stableKey }?.lastGrams
        guard let amount = spoken.amount(of: food, lastGrams: last) else { return nil }
        return Match(food: food, grams: amount.grams, quantity: amount.quantity, unit: amount.unit)
    }

    private static func meal(_ matches: [Match]) -> SpokenMeal {
        let kcal = matches.map { $0.food.nutrition(forGrams: $0.grams).kcal }
        return SpokenMeal(lines: matches.map { .init(name: $0.food.name, grams: $0.grams) },
                          kcal: kcal.contains(nil) ? nil : kcal.compactMap { $0 }.reduce(0, +),
                          sources: matches.map { .food($0.food, grams: $0.grams, quantity: $0.quantity, unit: $0.unit) })
    }
}
