import Foundation
import Observation

public extension NutritionCopy {
    /// Un aliment fréquent en un geste : sa dernière quantité, sinon sa première portion, sinon 100 g.
    static func ready(_ history: FoodHistoryItem) -> ReadyItem? {
        guard let id = history.food.id else { return nil }
        let portion = history.food.suggestedPortions.first
        let grams = history.lastGrams ?? portion?.grams ?? 100
        guard grams > 0 else { return nil }
        let draft = MealItemDraft.food(id: id, grams: grams, quantity: history.lastGrams == nil && portion != nil ? 1 : grams,
                                       quantityUnit: history.lastGrams == nil ? portion?.label : nil)
        return ReadyItem(draft: draft, name: history.food.name, nutrition: history.food.nutrition(forGrams: grams))
    }
}

/// L'onglet Nutrition : ce qui s'ajoute au journal du jour (lu depuis `TodayModel`) — objectifs secondaires,
/// favoris, recettes, aliments fréquents, repas des jours passés — et les gestes du journal (copier, ajouter,
/// modifier un aliment, enregistrer un favori). Écritures par la file, comme partout.
@MainActor
@Observable
public final class NutritionHomeModel {
    /// Les textes de la file, traduits par l'app.
    public struct Labels: Sendable {
        public var writes: NutritionWrites.Labels
        public var saveFavorite: @Sendable (String) -> String
        public var deleteFavorite: @Sendable (String) -> String
        public var updateItem: @Sendable (String) -> String
        public var deleteItem: @Sendable (String) -> String

        public init(writes: NutritionWrites.Labels = .init(),
                    saveFavorite: @escaping @Sendable (String) -> String = { $0 },
                    deleteFavorite: @escaping @Sendable (String) -> String = { $0 },
                    updateItem: @escaping @Sendable (String) -> String = { $0 },
                    deleteItem: @escaping @Sendable (String) -> String = { $0 }) {
            self.writes = writes
            self.saveFavorite = saveFavorite
            self.deleteFavorite = deleteFavorite
            self.updateItem = updateItem
            self.deleteItem = deleteItem
        }
    }

    /// Ce qui vient de se passer, pour le bandeau de confirmation.
    public enum Feedback: Equatable, Sendable {
        case added(name: String, kcal: Double?)
        case copied(count: Int, kcal: Double?)
        case favoriteSaved(name: String)
        case favoriteDeleted(name: String)
        case itemUpdated(name: String)
        case itemDeleted(name: String)
        case itemMoved(name: String)
    }

    /// Combien de jours passés sont lus (rattrapage, semaine, « Comme mardi »).
    public static let historyDays = 14

    public private(set) var microGoals: NutritionMicroGoals?
    public private(set) var favorites: Loadable<[MealTemplate]> = .idle
    public private(set) var recipes: [Recipe] = []
    public private(set) var frequent: [FoodHistoryItem] = []
    /// Les repas des `historyDays` jours avant le jour affiché.
    public private(set) var history: Loadable<[Meal]> = .idle
    /// Les repas d'un autre jour choisi dans « Ajouter » (onglet « Autre jour »).
    public private(set) var otherDays: [DayKey: Loadable<[Meal]>] = [:]
    public var feedback: Feedback?
    public var writeError: APIError?

    private let context: FadioContext
    private let labels: Labels
    /// Les repas créés ici, par « jour|moment » (identifiant local tant que la file ne les a pas envoyés).
    private var createdMeals: [String: String] = [:]
    private var historyDay: DayKey?
    private var deletedFavoriteIDs: Set<String> = []

    public init(context: FadioContext, labels: Labels = .init()) {
        self.context = context
        self.labels = labels
    }

    // MARK: Lecture

    /// Objectifs secondaires, favoris, recettes, aliments fréquents et repas des jours passés. Hors ligne : le cache.
    public func load(day: DayKey) async {
        let reader = context.reader
        if historyDay != day { history = .idle }
        historyDay = day
        history.startLoading()
        favorites.startLoading()
        async let goalsResult: Fresh<NutritionMicroGoals>? = try? reader.fetch(Endpoints.settings())
        async let recipesResult: Fresh<LenientList<Recipe>>? = try? reader.fetch(Endpoints.recipes())
        async let frequentResult: Fresh<LenientList<FoodHistoryItem>>? = try? reader.fetch(
            Endpoints.foodHistory(sort: .frequent, limit: 12))
        async let favoritesResult = reader.load(Endpoints.mealTemplates(), previous: favorites.map { LenientList(items: $0) },
                                                as: LenientList<MealTemplate>.self)
        async let historyResult = reader.load(
            Endpoints.meals(from: day.adding(days: -Self.historyDays), to: day.adding(days: -1), limit: 200),
            previous: history.map { LenientList(items: $0) }, as: LenientList<Meal>.self)

        if let fresh = await goalsResult { microGoals = fresh.value }
        if let fresh = await recipesResult { recipes = fresh.value.items }
        if let fresh = await frequentResult { frequent = fresh.value.items }
        let deleted = deletedFavoriteIDs
        favorites = (await favoritesResult).map { list in list.items.filter { template in !deleted.contains(template.id.rawValue) } }
        let loaded = await historyResult
        guard historyDay == day else { return }
        // Le serveur filtre par période ; on écarte quand même ce qui n'est pas strictement avant le jour affiché.
        history = loaded.map { list in list.items.filter { meal in meal.day.map { $0 < day } ?? false } }
    }

    /// Les repas d'un jour passé (onglet « Hier » ou « Autre jour »).
    public func meals(on day: DayKey) -> Loadable<[Meal]> {
        if let loaded = otherDays[day] { return loaded }
        if let historyDay, day < historyDay, day >= historyDay.adding(days: -Self.historyDays) {
            return history.map { meals in meals.filter { meal in meal.day == day } }
        }
        return .idle
    }

    public func loadMeals(on day: DayKey) async {
        if let historyDay, day < historyDay, day >= historyDay.adding(days: -Self.historyDays), history.value != nil { return }
        var current = otherDays[day] ?? .idle
        current.startLoading()
        otherDays[day] = current
        let loaded = await context.reader.load(Endpoints.meals(on: day), previous: .idle, as: LenientList<Meal>.self)
        otherDays[day] = loaded.map { list in list.items.filter { meal in meal.day.map { $0 == day } ?? true } }
    }

    // MARK: Dérivés

    /// Toutes les idées de repas connues : repas passés (les plus récents d'abord), favoris, recettes.
    public var ideas: [MealIdea] {
        let past = (history.value ?? []).sorted { ($0.date ?? "") > ($1.date ?? "") }
        return past.compactMap(MealIdea.from(meal:)) + (favorites.value ?? []).compactMap(MealIdea.from(template:))
            + recipes.compactMap(MealIdea.from(recipe:))
    }

    /// Le rattrapage d'hier (un repas principal non noté), s'il y en a un.
    public func catchUp(day: DayKey, slotKeys: [String], dismissed: Set<String>) -> CatchUpSuggestion? {
        guard day == context.today else { return nil }
        return CatchUp.find(yesterday: day.adding(days: -1), meals: history.value ?? [], slotKeys: slotKeys, dismissed: dismissed)
    }

    /// La semaine qui finit le jour affiché (7 jours), avec les repas du jour lus par `TodayModel`.
    public func week(day: DayKey, dayMeals: [Meal], proteinGoal: Double?, slotKeys: [String]) -> WeekMacros {
        let days = (0..<7).map { day.adding(days: $0 - 6) }
        let todays = dayMeals.filter { $0.day.map { $0 == day } ?? true }.map { meal -> Meal in
            var copy = meal
            if copy.date == nil { copy.date = day.rawValue }
            return copy
        }
        return WeekMacros.build(meals: (history.value ?? []) + todays, days: days, today: day, proteinGoal: proteinGoal,
                                slotKeys: slotKeys)
    }

    /// Les aliments fréquents, prêts en un geste (« En un tap »).
    public var habits: [ReadyItem] { frequent.compactMap { NutritionCopy.ready($0) } }

    /// Mes habituels à ce moment-là : ce que j'y ai mangé au moins deux fois ces deux dernières semaines, à la
    /// dernière dose. Rien de tel : mes aliments fréquents.
    public func usuals(slotKey: String) -> [ReadyItem] {
        let here = NutritionJournal.usuals(in: history.value ?? [], slotKey: slotKey)
        return here.isEmpty ? habits : here
    }

    // MARK: Écritures

    /// Le repas visé pour un moment : déjà créé ici, déjà présent ce jour-là, ou à créer.
    public func target(slotKey: String, day: DayKey, dayMeals: [Meal]) -> NutritionWrites.MealTarget {
        if let local = createdMeals[Self.key(day, slotKey)] { return .existing(id: local) }
        if let meal = dayMeals.first(where: { $0.mealSlotKey == slotKey && ($0.day.map { $0 == day } ?? true) }) {
            return .existing(id: meal.id.rawValue)
        }
        return .new(MealDraft(date: day, mealSlotKey: slotKey))
    }

    /// Ajoute des éléments à un moment du jour (aliment, favori, recette, repas recopié, boisson).
    @discardableResult
    public func add(_ items: [ReadyItem], to slotKey: String, day: DayKey, dayMeals: [Meal]) async -> Bool {
        guard !items.isEmpty else { return false }
        let destination = target(slotKey: slotKey, day: day, dayMeals: dayMeals)
        do {
            let plan = try NutritionWrites.addItems(items.map(\.source), to: destination, labels: labels.writes)
            if case .new = destination { createdMeals[Self.key(day, slotKey)] = plan.mealID }
            try await context.enqueue(plan)
            let kcal = items.compactMap(\.nutrition.kcal).reduce(0, +)
            let total: Double? = kcal > 0 ? kcal : nil
            if items.count == 1 {
                feedback = Feedback.added(name: items[0].name, kcal: total)
            } else {
                feedback = Feedback.copied(count: items.count, kcal: total)
            }
            writeError = nil
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }

    @discardableResult
    public func add(_ idea: MealIdea, to slotKey: String, day: DayKey, dayMeals: [Meal]) async -> Bool {
        await add(idea.items, to: slotKey, day: day, dayMeals: dayMeals)
    }

    /// Recopie un repas passé (onglets « Hier » et « Autre jour »).
    @discardableResult
    public func copy(_ meal: Meal, to slotKey: String, day: DayKey, dayMeals: [Meal]) async -> Bool {
        await add(NutritionCopy.ready(meal), to: slotKey, day: day, dayMeals: dayMeals)
    }

    /// Enregistre un moment du journal en repas favori.
    @discardableResult
    public func saveFavorite(_ section: MealSection, name: String, slotLabel: String) async -> Bool {
        guard let draft = NutritionCopy.template(from: section, name: name, slotLabel: slotLabel) else { return false }
        do {
            try await context.writer.enqueue(Endpoints.createMealTemplate(draft), label: labels.saveFavorite(draft.name), produces: nil)
            let local = MealTemplate(id: FlexibleID(LocalID().rawValue), name: draft.name, mealSlotKey: section.slotKey,
                                     items: draft.payload.items)
            favorites = .loaded((favorites.value ?? []) + [local], isStale: favorites.isStale)
            feedback = .favoriteSaved(name: draft.name)
            writeError = nil
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }

    public func deleteFavorite(_ template: MealTemplate) async {
        do {
            try await context.writer.enqueue(Endpoints.deleteMealTemplate(id: template.id), label: labels.deleteFavorite(template.name),
                                             produces: nil)
            deletedFavoriteIDs.insert(template.id.rawValue)
            favorites = favorites.map { list in list.filter { $0.id != template.id } }
            feedback = .favoriteDeleted(name: template.name)
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }

    /// Change le poids d'un aliment du journal (les valeurs sont recalculées par le serveur).
    /// `food` : la fiche corrigée à laquelle rattacher la ligne.
    @discardableResult
    public func setGrams(_ grams: Double, quantity: Double? = nil, unit: String? = nil, food: Food? = nil, for item: JournalItem) async -> Bool {
        guard grams > 0, grams <= 10_000 else { return false }
        do {
            let request = try Endpoints.updateMealItem(mealID: item.mealID, itemID: item.item.id.rawValue, MealItemPatch(foodItemId: food?.id, grams: grams, quantity: quantity, quantityUnit: unit))
            try await context.writer.enqueue(request, label: labels.updateItem(item.item.name ?? ""), produces: nil)
            feedback = .itemUpdated(name: item.item.name ?? "")
            writeError = nil
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }

    @discardableResult
    public func delete(_ item: JournalItem) async -> Bool {
        do {
            try await context.writer.enqueue(Endpoints.deleteMealItem(mealID: item.mealID, itemID: item.item.id.rawValue),
                                             label: labels.deleteItem(item.item.name ?? ""), produces: nil)
            feedback = .itemDeleted(name: item.item.name ?? "")
            writeError = nil
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }

    /// Déplace un aliment vers un autre moment : il n'y a pas de route pour changer de repas, on recopie
    /// l'élément (au poids voulu) puis on retire l'original.
    @discardableResult
    public func move(_ item: JournalItem, grams: Double? = nil, to slotKey: String, day: DayKey, dayMeals: [Meal]) async -> Bool {
        guard slotKey != item.slotKey, var ready = NutritionCopy.ready(item.item) else { return false }
        if let grams, let old = item.item.grams, old > 0, grams > 0, grams != old {
            let values = NutritionJournal.scaled(item.item.nutrition, from: old, to: grams)
            let draft = NutritionCopy.draft(foodItemId: item.item.foodItemId, name: ready.name, grams: grams, quantity: nil,
                                            unit: nil, nutrition: values)
            ready = ReadyItem(draft: draft, name: ready.name, nutrition: values)
        }
        guard await add([ready], to: slotKey, day: day, dayMeals: dayMeals) else { return false }
        guard await delete(item) else { return false }
        feedback = .itemMoved(name: item.item.name ?? "")
        return true
    }

    private static func key(_ day: DayKey, _ slotKey: String) -> String { "\(day.rawValue)|\(slotKey)" }
}
