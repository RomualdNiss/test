import Foundation

// Le journal du jour par repas (onglet Nutrition) : sommes de macros par repas et par aliment, répartition
// d'une macro entre les repas, objectifs secondaires. Calculs d'AFFICHAGE seulement : les totaux qui font foi
// (journée, repas) viennent du serveur quand il les donne.

/// Les trois macros, dans l'ordre d'affichage (protéines, glucides, lipides).
public enum MacroKey: String, CaseIterable, Hashable, Sendable {
    case protein, carbs, fat

    /// Les grammes de cette macro dans des valeurs (0 si absente).
    public func grams(in values: NutritionValues) -> Double {
        switch self {
        case .protein: return max(values.protein ?? 0, 0)
        case .carbs: return max(values.carbs ?? 0, 0)
        case .fat: return max(values.fat ?? 0, 0)
        }
    }

    /// 4 kcal par gramme pour les protéines et les glucides, 9 pour les lipides.
    public var kcalPerGram: Double { self == .fat ? 9 : 4 }
}

/// La part de l'énergie de chaque macro (barre empilée d'un repas ou d'un aliment). Somme = 1, ou tout à 0.
public struct MacroEnergyShare: Equatable, Sendable {
    public var protein: Double
    public var carbs: Double
    public var fat: Double

    public init(_ values: NutritionValues) {
        let p = MacroKey.protein.grams(in: values) * MacroKey.protein.kcalPerGram
        let c = MacroKey.carbs.grams(in: values) * MacroKey.carbs.kcalPerGram
        let f = MacroKey.fat.grams(in: values) * MacroKey.fat.kcalPerGram
        let total = p + c + f
        if total > 0 {
            protein = p / total
            carbs = c / total
            fat = f / total
        } else {
            protein = 0
            carbs = 0
            fat = 0
        }
    }

    public var isEmpty: Bool { protein + carbs + fat <= 0 }

    public func share(of macro: MacroKey) -> Double {
        switch macro {
        case .protein: return protein
        case .carbs: return carbs
        case .fat: return fat
        }
    }
}

/// Un aliment d'un repas du journal (le repas qui le contient + l'élément enregistré).
public struct JournalItem: Identifiable, Equatable, Sendable {
    public let mealID: String
    public let slotKey: String
    public let item: MealItem

    public init(mealID: String, slotKey: String, item: MealItem) {
        self.mealID = mealID
        self.slotKey = slotKey
        self.item = item
    }

    public var id: String { "\(mealID)/\(item.id.rawValue)" }
    public var nutrition: NutritionValues { item.nutrition }
}

/// Un moment de repas du jour : ses repas (souvent un seul), ses aliments et ses totaux.
public struct MealSection: Identifiable, Equatable, Sendable {
    public let slotKey: String
    public let meals: [Meal]
    public let items: [JournalItem]
    /// La somme des totaux des repas du moment (ceux du serveur quand il les donne).
    public let totals: NutritionValues

    public var id: String { slotKey }
    public var isEmpty: Bool { items.isEmpty }
    public var kcal: Double { max(totals.kcal ?? 0, 0) }
    /// Le repas à ouvrir pour le modifier (le premier du moment).
    public var primaryMealID: String? { meals.first?.id.rawValue }
    public var share: MacroEnergyShare { MacroEnergyShare(totals) }

    public func grams(_ macro: MacroKey) -> Double { macro.grams(in: totals) }

    /// L'heure du repas (`consumedAt`/`createdAt` du premier repas), s'il y en a une.
    public var timestamp: String? { meals.compactMap(\.consumedAt).sorted().first }
}

public enum NutritionJournal {
    /// Les sections du jour, dans l'ordre des moments de l'utilisateur ; un moment inconnu des réglages
    /// (ancien moment, import) est ajouté à la fin. Un repas daté d'un autre jour est ignoré.
    public static func sections(meals: [Meal], slotKeys: [String], day: DayKey?) -> [MealSection] {
        let keys = slotKeys.isEmpty ? MealSlots.defaultKeys : slotKeys
        let ofDay = meals.filter { meal in
            guard let day, let mealDay = meal.day else { return true }
            return mealDay == day
        }
        var order = keys
        for meal in ofDay {
            let key = meal.mealSlotKey ?? "snack"
            if !order.contains(key) { order.append(key) }
        }
        return order.map { key in
            let slotMeals = ofDay.filter { ($0.mealSlotKey ?? "snack") == key }
            let items = slotMeals.flatMap { meal in
                meal.items.map { JournalItem(mealID: meal.id.rawValue, slotKey: key, item: $0) }
            }
            let totals = slotMeals.reduce(NutritionValues()) { $0 + $1.totals }
            return MealSection(slotKey: key, meals: slotMeals, items: items, totals: totals)
        }
    }

    /// Le total des sections (affichage, quand la journée du serveur ne le donne pas).
    public static func total(of sections: [MealSection]) -> NutritionValues {
        sections.reduce(NutritionValues()) { $0 + $1.totals }
    }

    /// L'heure et la minute locales d'un horodatage ISO 8601 (nil si illisible).
    public static func clock(of timestamp: String, timeZone: TimeZone) -> (hour: Int, minute: Int)? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = withFraction.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = parts.hour, let minute = parts.minute else { return nil }
        return (hour, minute)
    }

    /// Les valeurs d'un élément pour un autre poids (aperçu de la fiche : ± 10 g). Le serveur recalcule ensuite.
    public static func scaled(_ values: NutritionValues, from oldGrams: Double, to newGrams: Double) -> NutritionValues {
        guard oldGrams > 0, newGrams.isFinite, newGrams >= 0 else { return values }
        let factor = newGrams / oldGrams
        func s(_ value: Double?) -> Double? { value.map { $0 * factor } }
        return NutritionValues(kcal: s(values.kcal), protein: s(values.protein), carbs: s(values.carbs), fat: s(values.fat),
                               fiber: s(values.fiber), sugar: s(values.sugar), saturatedFat: s(values.saturatedFat),
                               sodiumMg: s(values.sodiumMg))
    }

    /// La part d'un objectif du jour (0…, non bornée : 1,2 = 120 %). Nil sans objectif.
    public static func dayShare(_ value: Double, goal: Double?) -> Double? {
        guard let goal, goal > 0, value.isFinite else { return nil }
        return max(value, 0) / goal
    }
}

// MARK: - Une macro par repas (« Protéines par repas »)

public struct MacroSplitRow: Identifiable, Equatable, Sendable {
    public let slotKey: String
    public let grams: Double
    /// Rien de noté à ce moment.
    public let isEmpty: Bool
    /// La part de l'objectif du jour (0…1), pour la barre.
    public let fraction: Double

    public var id: String { slotKey }
}

public struct MacroSplit: Equatable, Sendable {
    public let macro: MacroKey
    public let goal: Double?
    public let rows: [MacroSplitRow]
    public let eaten: Double
    /// Ce qui reste pour atteindre l'objectif (nil sans objectif ; 0 s'il est atteint).
    public let remaining: Double?
    /// Le prochain moment encore vide (« pour le dîner »), s'il y en a un.
    public let nextEmptySlotKey: String?

    public static func build(sections: [MealSection], macro: MacroKey, goal: Double?) -> MacroSplit {
        let validGoal = goal.flatMap { $0 > 0 ? $0 : nil }
        let rows = sections.map { section -> MacroSplitRow in
            let grams = section.grams(macro)
            let fraction = validGoal.map { min(max(grams / $0, 0), 1) } ?? 0
            return MacroSplitRow(slotKey: section.slotKey, grams: grams, isEmpty: section.isEmpty, fraction: fraction)
        }
        let eaten = rows.map(\.grams).reduce(0, +)
        let remaining = validGoal.map { max($0 - eaten, 0) }
        // Le premier moment vide APRÈS le dernier moment noté (on ne propose pas de rattraper le matin à 20 h).
        let lastLogged = rows.lastIndex { !$0.isEmpty } ?? -1
        let next = rows.enumerated().first { $0.offset > lastLogged && $0.element.isEmpty }?.element.slotKey
        return MacroSplit(macro: macro, goal: validGoal, rows: rows, eaten: eaten, remaining: remaining, nextEmptySlotKey: next)
    }
}

// MARK: - Objectif par repas

public enum MealProteinGoal {
    /// Le seuil proposé : au moins 30 g de protéines à chaque repas.
    public static let defaultTarget: Double = 30

    public static func isReached(_ section: MealSection, target: Double = defaultTarget) -> Bool {
        !section.isEmpty && section.grams(.protein) >= target
    }
}

// MARK: - Objectifs secondaires (parité avec l'app web : nutritionGoals.js)

/// Fibres (cible), sucres, AG saturés et sel (plafonds). Le sel se lit en grammes : sodium × 2,5.
public enum MicroNutrient: String, CaseIterable, Hashable, Sendable {
    case fiber, sugar, saturatedFat, salt

    /// Une cible se réussit en l'atteignant ; un plafond, en restant dessous.
    public var isLimit: Bool { self != .fiber }

    /// La valeur en grammes (le sel est déduit du sodium).
    public func grams(in values: NutritionValues) -> Double? {
        switch self {
        case .fiber: return values.fiber
        case .sugar: return values.sugar
        case .saturatedFat: return values.saturatedFat
        case .salt: return values.sodiumMg.map { $0 * 2.5 / 1000 }
        }
    }

    /// L'objectif en grammes, nil s'il est désactivé (0 ou absent).
    public func goal(in goals: NutritionMicroGoals?) -> Double? {
        guard let goals else { return nil }
        let raw: Double?
        switch self {
        case .fiber: raw = goals.fiberGoal
        case .sugar: raw = goals.sugarLimit
        case .saturatedFat: raw = goals.saturatedFatLimit
        case .salt: raw = goals.sodiumLimitMg.map { $0 * 2.5 / 1000 }
        }
        guard let raw, raw > 0 else { return nil }
        return raw
    }
}

public struct MicroGoalRow: Identifiable, Equatable, Sendable {
    public let nutrient: MicroNutrient
    public let grams: Double
    public let goal: Double?
    /// La part de l'objectif (0…1) pour la barre, 0 sans objectif.
    public let fraction: Double
    /// Cible atteinte (fibres).
    public let reached: Bool
    /// Plafond dépassé (sucres, AG saturés, sel).
    public let exceeded: Bool

    public var id: String { nutrient.rawValue }

    /// Les lignes à montrer : une par objectif réglé. Sans aucun objectif réglé, les valeurs connues du jour
    /// (fibres, sucres, sel) sont montrées sans barre, pour ne pas cacher l'information.
    public static func build(totals: NutritionValues, goals: NutritionMicroGoals?) -> [MicroGoalRow] {
        let withGoal: [MicroGoalRow] = MicroNutrient.allCases.compactMap { nutrient in
            guard let goal = nutrient.goal(in: goals) else { return nil }
            return row(nutrient, totals: totals, goal: goal)
        }
        if !withGoal.isEmpty { return withGoal }
        return [MicroNutrient.fiber, .sugar, .salt].compactMap { nutrient in
            guard let value = nutrient.grams(in: totals), value > 0 else { return nil }
            return row(nutrient, totals: totals, goal: nil)
        }
    }

    private static func row(_ nutrient: MicroNutrient, totals: NutritionValues, goal: Double?) -> MicroGoalRow {
        let value = max(nutrient.grams(in: totals) ?? 0, 0)
        let fraction = goal.map { min(max(value / $0, 0), 1) } ?? 0
        let reached = goal.map { !nutrient.isLimit && value >= $0 } ?? false
        let exceeded = goal.map { nutrient.isLimit && value > $0 } ?? false
        return MicroGoalRow(nutrient: nutrient, grams: value, goal: goal, fraction: fraction, reached: reached, exceeded: exceeded)
    }
}

public extension NutritionJournal {
    /// Les aliments mangés au moins `minimum` fois à un moment, du plus fréquent au moins fréquent (à égalité, le
    /// plus récent d'abord), chacun à sa dernière dose.
    static func usuals(in meals: [Meal], slotKey: String, minimum: Int = 2) -> [ReadyItem] {
        struct Entry { var count: Int, last: ReadyItem, order: Int }
        var found: [String: Entry] = [:]
        let recentFirst = meals.filter { $0.mealSlotKey == slotKey }
            .sorted { ($0.day?.rawValue ?? "") > ($1.day?.rawValue ?? "") }
        var order = 0
        for meal in recentFirst {
            for item in meal.items {
                guard let ready = NutritionCopy.ready(item), !ready.name.isEmpty else { continue }
                let key = item.foodItemId?.rawValue ?? ready.name.lowercased()
                if found[key] == nil {
                    found[key] = Entry(count: 1, last: ready, order: order)
                    order += 1
                } else {
                    found[key]?.count += 1
                }
            }
        }
        return found.values.filter { $0.count >= minimum }
            .sorted { $0.count == $1.count ? $0.order < $1.order : $0.count > $1.count }
            .map(\.last)
    }
}
