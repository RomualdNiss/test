import Foundation

// Copier un repas, repas favoris, « Pour boucler ta journée », rattrapage d'un repas oublié et macros de la semaine.

/// Un élément prêt à ajouter, avec son nom (pour la file et l'affichage).
public struct ReadyItem: Equatable, Sendable {
    public let draft: MealItemDraft
    public let name: String
    public let nutrition: NutritionValues

    public init(draft: MealItemDraft, name: String, nutrition: NutritionValues) {
        self.draft = draft
        self.name = name
        self.nutrition = nutrition
    }

    public var source: NutritionWrites.ItemSource { .draft(draft, name: name) }
}

public enum NutritionCopy {
    /// Recopier un élément enregistré : l'aliment du catalogue (recalculé par le serveur) ou la saisie libre
    /// avec toutes ses valeurs. Nil sans poids.
    public static func ready(_ item: MealItem) -> ReadyItem? {
        guard let grams = item.grams, grams > 0 else { return nil }
        let name = item.name ?? ""
        return ReadyItem(draft: draft(foodItemId: item.foodItemId, name: name, grams: grams, quantity: item.quantity,
                                      unit: item.quantityUnit, nutrition: item.nutrition),
                         name: name, nutrition: item.nutrition)
    }

    public static func ready(_ item: MealTemplateItem) -> ReadyItem? {
        guard item.grams > 0 else { return nil }
        return ReadyItem(draft: draft(foodItemId: item.foodItemId, name: item.name, grams: item.grams, quantity: item.quantity,
                                      unit: item.quantityUnit, nutrition: item.nutrition),
                         name: item.name, nutrition: item.nutrition)
    }

    /// Une portion de recette (la première portion de la recette, sinon `grams`).
    public static func ready(_ recipe: Recipe, grams: Double? = nil) -> ReadyItem? {
        guard let weight = grams ?? recipe.portions.first?.grams, weight > 0 else { return nil }
        let factor = weight / 100
        func s(_ value: Double?) -> Double? { value.map { $0 * factor } }
        let values = NutritionValues(kcal: s(recipe.kcalPer100g), protein: s(recipe.proteinPer100g),
                                     carbs: s(recipe.carbsPer100g), fat: s(recipe.fatPer100g))
        let unit = recipe.portions.first?.label
        return ReadyItem(draft: .food(id: recipe.id, grams: weight, quantity: unit == nil ? nil : 1, quantityUnit: unit),
                         name: recipe.name, nutrition: values)
    }

    static func draft(foodItemId: FlexibleID?, name: String, grams: Double, quantity: Double?, unit: String?,
                      nutrition: NutritionValues) -> MealItemDraft {
        if let foodItemId {
            return .food(id: foodItemId, grams: grams, quantity: quantity, quantityUnit: unit)
        }
        var draft = MealItemDraft.freeform(name: name, grams: grams, kcal: nutrition.kcal, protein: nutrition.protein,
                                           carbs: nutrition.carbs, fat: nutrition.fat)
        draft.fiber = nutrition.fiber
        draft.sugar = nutrition.sugar
        draft.saturatedFat = nutrition.saturatedFat
        draft.sodiumMg = nutrition.sodiumMg
        return draft
    }

    /// Les éléments d'un repas à recopier.
    public static func ready(_ meal: Meal) -> [ReadyItem] { meal.items.compactMap { ready($0) } }

    /// Un favori à partir d'un moment du journal.
    public static func template(from section: MealSection, name: String, slotLabel: String) -> MealTemplateDraft? {
        let items = section.items.map { MealTemplateItem(item: $0.item) }.filter { $0.grams > 0 }
        guard !items.isEmpty, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return MealTemplateDraft(name: name, mealSlotKey: section.slotKey, mealSlotLabel: slotLabel, items: items)
    }
}

// MARK: - Idées de repas

/// Un repas qu'on peut ajouter d'un geste : un repas passé, un favori ou une recette.
public struct MealIdea: Identifiable, Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        /// Un repas déjà mangé ce jour-là (« Comme mardi »).
        case pastMeal(day: DayKey, slotKey: String?)
        case favorite(id: String)
        case recipe(id: String)
    }

    public let id: String
    public let name: String
    public let origin: Origin
    public let items: [ReadyItem]

    public init(id: String, name: String, origin: Origin, items: [ReadyItem]) {
        self.id = id
        self.name = name
        self.origin = origin
        self.items = items
    }

    public var totals: NutritionValues { items.reduce(NutritionValues()) { $0 + $1.nutrition } }
    public var kcal: Double { max(totals.kcal ?? 0, 0) }
    public var protein: Double { MacroKey.protein.grams(in: totals) }
    /// Les noms des aliments (« Saumon, patate douce, haricots »).
    public var itemNames: [String] { items.map(\.name).filter { !$0.isEmpty } }

    public static func from(meal: Meal) -> MealIdea? {
        let items = NutritionCopy.ready(meal)
        guard !items.isEmpty, let day = meal.day else { return nil }
        return MealIdea(id: "meal:\(meal.id.rawValue)", name: meal.name ?? "", origin: .pastMeal(day: day, slotKey: meal.mealSlotKey),
                        items: items)
    }

    public static func from(template: MealTemplate) -> MealIdea? {
        let items = template.items.compactMap { NutritionCopy.ready($0) }
        guard !items.isEmpty else { return nil }
        return MealIdea(id: "fav:\(template.id.rawValue)", name: template.name, origin: .favorite(id: template.id.rawValue), items: items)
    }

    public static func from(recipe: Recipe) -> MealIdea? {
        guard let item = NutritionCopy.ready(recipe) else { return nil }
        return MealIdea(id: "recipe:\(recipe.id.rawValue)", name: recipe.name, origin: .recipe(id: recipe.id.rawValue), items: [item])
    }
}

/// Pourquoi une idée est proposée pour finir la journée.
public enum IdeaFit: String, Equatable, Sendable {
    /// Ses calories collent à ce qui reste.
    case matchesRemaining
    /// La plus riche en protéines, pour finir l'objectif.
    case finishesProtein
    /// Légère : la moitié de ce qui reste, ou moins.
    case light
}

public struct ClosingSuggestion: Identifiable, Equatable, Sendable {
    public let idea: MealIdea
    public let fit: IdeaFit
    public var id: String { idea.id }
}

/// « Pour boucler ta journée » : au plus trois repas déjà connus qui tiennent dans ce qui reste.
public enum DayClosing {
    /// En dessous, la journée est bouclée : rien à proposer.
    public static let minimumRemainingKcal: Double = 80

    public static func suggest(remainingKcal: Double?, remainingProtein: Double?, ideas: [MealIdea], limit: Int = 3) -> [ClosingSuggestion] {
        guard let remaining = remainingKcal, remaining >= minimumRemainingKcal, limit > 0 else { return [] }
        // Une idée par nom (le même repas mangé trois fois n'est proposé qu'une fois), qui tient dans le reste (+10 %).
        var seen = Set<String>()
        let fitting = ideas.filter { idea in
            let key = FoodSearchRanking.normalize(idea.itemNames.joined(separator: ",") + "|" + idea.name)
            guard idea.kcal > 0, idea.kcal <= remaining * 1.1, !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
        let proteinLeft = max(remainingProtein ?? 0, 0)
        func closeness(_ idea: MealIdea) -> Double {
            let kcalGap = abs(remaining - idea.kcal) / remaining
            let proteinGap = proteinLeft > 0 ? abs(proteinLeft - idea.protein) / proteinLeft : 0
            return kcalGap + 0.5 * proteinGap
        }
        var picked: [ClosingSuggestion] = []
        func take(_ idea: MealIdea?, _ fit: IdeaFit) {
            guard let idea, picked.count < limit, !picked.contains(where: { $0.idea.id == idea.id }) else { return }
            picked.append(ClosingSuggestion(idea: idea, fit: fit))
        }
        let byCloseness = fitting.sorted { closeness($0) < closeness($1) }
        take(byCloseness.first { $0.kcal >= remaining * 0.6 }, .matchesRemaining)
        if proteinLeft >= 5 {
            let unused = fitting.filter { idea in !picked.contains { $0.idea.id == idea.id } }
            take(unused.max { ($0.protein, -$0.kcal) < ($1.protein, -$1.kcal) }, .finishesProtein)
        }
        let light = fitting.filter { idea in idea.kcal <= remaining * 0.5 && !picked.contains { $0.idea.id == idea.id } }
        take(light.min { $0.kcal < $1.kcal }, .light)
        for idea in byCloseness { take(idea, .matchesRemaining) }
        return picked
    }
}

// MARK: - Rattrapage d'un repas oublié

public struct CatchUpSuggestion: Equatable, Sendable {
    /// Le jour où le moment manque (hier).
    public let day: DayKey
    public let slotKey: String
    /// Ce qu'on mange d'habitude à ce moment (le repas passé le plus fréquent), s'il y en a un.
    public let usual: MealIdea?
}

public enum CatchUp {
    /// Les moments qu'on rattrape : les repas principaux (une collation sautée n'est pas un oubli).
    static let mainSlots: Set<String> = ["breakfast", "lunch", "dinner"]

    /// Hier, un repas principal manque alors que la journée a été notée : on propose de le rattraper.
    /// `dismissed` : les « jour|moment » déjà écartés (« J'ai sauté »).
    public static func find(yesterday: DayKey, meals: [Meal], slotKeys: [String], dismissed: Set<String>) -> CatchUpSuggestion? {
        let ofYesterday = meals.filter { $0.day == yesterday && !$0.items.isEmpty }
        guard !ofYesterday.isEmpty else { return nil }
        let logged = Set(ofYesterday.compactMap(\.mealSlotKey))
        let keys = slotKeys.isEmpty ? MealSlots.defaultKeys : slotKeys
        guard let missing = keys.last(where: { mainSlots.contains($0) && !logged.contains($0) }),
              !dismissed.contains(key(day: yesterday, slotKey: missing)) else { return nil }
        let usual = UsualMeal.find(slotKey: missing, before: yesterday, meals: meals)?.meal
        return CatchUpSuggestion(day: yesterday, slotKey: missing, usual: usual)
    }

    public static func key(day: DayKey, slotKey: String) -> String { "\(day.rawValue)|\(slotKey)" }
}

/// Le repas mangé le plus souvent à un moment de la journée.
public struct UsualMeal: Equatable, Sendable {
    public let meal: MealIdea
    /// Le nombre de fois où le même repas a été noté.
    public let count: Int

    /// `minimum` : le nombre de fois à partir duquel c'est une habitude.
    public static func find(slotKey: String, before day: DayKey, meals: [Meal], minimum: Int = 1) -> UsualMeal? {
        let past = meals.filter { meal in meal.mealSlotKey == slotKey && (meal.day.map { $0 < day } ?? false) }
        var counts: [String: (count: Int, meal: Meal)] = [:]
        for meal in past {
            let signature = meal.items.compactMap(\.name).map(FoodSearchRanking.normalize).sorted().joined(separator: ",")
            guard !signature.isEmpty else { continue }
            let current = counts[signature]
            // Le plus récent des repas identiques représente le groupe.
            let newest = current.map { ($0.meal.day ?? day) > (meal.day ?? day) ? $0.meal : meal } ?? meal
            counts[signature] = ((current?.count ?? 0) + 1, newest)
        }
        let ranked = counts.values.sorted { a, b in
            a.count != b.count ? a.count > b.count : (a.meal.day ?? day) > (b.meal.day ?? day)
        }
        guard let best = ranked.first, best.count >= minimum, let idea = MealIdea.from(meal: best.meal) else { return nil }
        return UsualMeal(meal: idea, count: best.count)
    }
}

// MARK: - La semaine en macros

public enum DayGoalStatus: String, Equatable, Sendable {
    case reached, missed
    /// Aujourd'hui, pas encore atteint : la journée n'est pas finie.
    case inProgress
    /// Des repas, mais pas d'objectif réglé.
    case logged
    case noData
}

public struct WeekDayMacro: Identifiable, Equatable, Sendable {
    public let day: DayKey
    public let protein: Double?
    public let status: DayGoalStatus
    public var id: String { day.rawValue }
}

public struct SlotProteinAverage: Identifiable, Equatable, Sendable {
    public let slotKey: String
    public let average: Double
    /// Le nombre de jours où ce moment a été noté.
    public let days: Int
    /// Sous les trois quarts de l'objectif par repas.
    public let isLow: Bool
    public var id: String { slotKey }
}

public struct WeekMacros: Equatable, Sendable {
    public let days: [WeekDayMacro]
    public let averages: [SlotProteinAverage]
    /// Le moment le plus souvent trop léger en protéines (au moins deux jours notés).
    public let weakestSlotKey: String?

    public var reachedCount: Int { days.filter { $0.status == .reached }.count }
    /// Les jours finis et notés (aujourd'hui exclu tant qu'il n'est pas atteint).
    public var countedDays: Int { days.filter { $0.status == .reached || $0.status == .missed }.count }

    /// `days` : les 7 jours montrés (le plus ancien d'abord). `meals` : les repas de la période (avec leur date).
    public static func build(meals: [Meal], days: [DayKey], today: DayKey, proteinGoal: Double?, slotKeys: [String],
                             perMealTarget: Double = MealProteinGoal.defaultTarget) -> WeekMacros {
        let goal = proteinGoal.flatMap { $0 > 0 ? $0 : nil }
        let dayRows = days.map { day -> WeekDayMacro in
            let ofDay = meals.filter { $0.day == day && !$0.items.isEmpty }
            guard !ofDay.isEmpty else { return WeekDayMacro(day: day, protein: nil, status: day == today ? .inProgress : .noData) }
            let protein = ofDay.map { MacroKey.protein.grams(in: $0.totals) }.reduce(0, +)
            let status: DayGoalStatus
            if let goal {
                if protein >= goal { status = .reached } else { status = day == today ? .inProgress : .missed }
            } else {
                status = day == today ? .inProgress : .logged
            }
            return WeekDayMacro(day: day, protein: protein, status: status)
        }
        // Moyennes par moment sur les jours finis (aujourd'hui n'est pas fini).
        let finished = Set(days.filter { $0 < today })
        let keys = slotKeys.isEmpty ? MealSlots.defaultKeys : slotKeys
        let averages = keys.compactMap { key -> SlotProteinAverage? in
            var perDay: [DayKey: Double] = [:]
            for meal in meals where meal.mealSlotKey == key && !meal.items.isEmpty {
                guard let day = meal.day, finished.contains(day) else { continue }
                perDay[day, default: 0] += MacroKey.protein.grams(in: meal.totals)
            }
            guard !perDay.isEmpty else { return nil }
            let average = perDay.values.reduce(0, +) / Double(perDay.count)
            return SlotProteinAverage(slotKey: key, average: average, days: perDay.count, isLow: average < perMealTarget * 0.75)
        }
        let weakest = averages.filter { $0.isLow && $0.days >= 2 }.min { $0.average < $1.average }?.slotKey
        return WeekMacros(days: dayRows, averages: averages, weakestSlotKey: weakest)
    }
}
