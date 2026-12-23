import Foundation
import Observation

/// Voir et modifier un repas : quantités, suppression d'éléments, changement de moment, suppression.
/// Les modifications partent dans la file ; les valeurs recalculées arrivent au prochain rechargement.
@MainActor
@Observable
public final class MealEditModel {
    public let day: DayKey
    public let mealID: String
    public private(set) var meal: Loadable<Meal> = .idle
    public private(set) var slots: [MealSlot] = MealSlots.defaultKeys.map { MealSlot(key: $0) }
    /// Les éléments modifiés dont on attend les valeurs recalculées par le serveur.
    public private(set) var pendingItemIDs: Set<String> = []
    public private(set) var isDeleted = false
    public var writeError: APIError?

    private let context: FadioContext
    private let labels: Labels

    /// Les textes de la file, traduits par l'app.
    public struct Labels: Sendable {
        public var updateItem: @Sendable (String) -> String
        public var deleteItem: @Sendable (String) -> String
        public var moveMeal: @Sendable (String) -> String
        public var deleteMeal: @Sendable () -> String

        public init(updateItem: @escaping @Sendable (String) -> String = { $0 },
                    deleteItem: @escaping @Sendable (String) -> String = { $0 },
                    moveMeal: @escaping @Sendable (String) -> String = { $0 },
                    deleteMeal: @escaping @Sendable () -> String = { "meal" }) {
            self.updateItem = updateItem
            self.deleteItem = deleteItem
            self.moveMeal = moveMeal
            self.deleteMeal = deleteMeal
        }
    }

    public init(context: FadioContext, day: DayKey, mealID: String, labels: Labels = .init()) {
        self.context = context
        self.day = day
        self.mealID = mealID
        self.labels = labels
    }

    /// Un repas créé hors ligne n'existe pas encore sur le serveur : on ne peut que l'attendre.
    public var isPendingSync: Bool { LocalID(rawValue: mealID) != nil }

    public func load() async {
        let settings: Fresh<LenientObject<UserSettings>>? = try? await context.reader.fetch(Endpoints.settings())
        if let settings { slots = settings.value.value.resolvedMealSlots }
        guard !isPendingSync else { return }
        let previous = meal
        meal.startLoading()
        let loaded: Loadable<LenientObject<Meal>> = await context.reader.load(Endpoints.meal(id: FlexibleID(mealID)), previous: .idle)
        meal = Self.merge(loaded.map(\.value), previous: previous.value)
        if case .loaded = meal { pendingItemIDs = [] }
    }

    /// Garde la valeur précédente si le rechargement échoue.
    static func merge(_ loaded: Loadable<Meal>, previous: Meal?) -> Loadable<Meal> {
        if case .failed(let error, nil) = loaded, let previous { return .failed(error, previous: previous) }
        return loaded
    }

    public var slotKey: String? { meal.value?.mealSlotKey }

    /// Change le poids (et éventuellement la portion saisie) d'un élément.
    public func setGrams(_ grams: Double, quantity: Double? = nil, unit: String? = nil, food: Food? = nil, for item: MealItem) async {
        guard grams > 0, grams <= 10_000, var current = meal.value,
              let index = current.items.firstIndex(where: { $0.id == item.id }) else { return }
        let patch = MealItemPatch(foodItemId: food?.id, grams: grams, quantity: quantity, quantityUnit: unit)
        do {
            let request = try Endpoints.updateMealItem(mealID: mealID, itemID: item.id.rawValue, patch)
            try await context.writer.enqueue(request, label: labels.updateItem(item.name ?? ""), produces: nil)
            if let food {
                current.items[index].foodItem = food
                current.items[index].foodItemId = food.id
            }
            current.items[index].grams = grams
            current.items[index].quantity = quantity
            current.items[index].quantityUnit = unit
            meal = .loaded(current, isStale: meal.isStale)
            pendingItemIDs.insert(item.id.rawValue)
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }

    public func delete(_ item: MealItem) async {
        guard var current = meal.value else { return }
        do {
            try await context.writer.enqueue(Endpoints.deleteMealItem(mealID: mealID, itemID: item.id.rawValue),
                                             label: labels.deleteItem(item.name ?? ""), produces: nil)
            current.items.removeAll { $0.id == item.id }
            meal = .loaded(current, isStale: meal.isStale)
            // Les totaux du serveur comptent encore l'élément : masqués jusqu'au prochain rechargement.
            pendingItemIDs.insert(item.id.rawValue)
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }

    /// Déplace le repas vers un autre moment de la journée.
    public func move(to slotKey: String) async {
        guard var current = meal.value, current.mealSlotKey != slotKey else { return }
        do {
            let request = try Endpoints.updateMeal(id: FlexibleID(mealID), MealPatch(mealSlotKey: slotKey))
            try await context.writer.enqueue(request, label: labels.moveMeal(slotKey), produces: nil)
            current.mealSlotKey = slotKey
            meal = .loaded(current, isStale: meal.isStale)
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }

    public func deleteMeal() async {
        do {
            try await context.writer.enqueue(Endpoints.deleteMeal(id: FlexibleID(mealID)), label: labels.deleteMeal(), produces: nil)
            isDeleted = true
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }

    /// Les totaux affichés : ceux du serveur, masqués tant qu'une modification attend son recalcul.
    public var displayedTotals: NutritionValues? {
        guard let meal = meal.value, pendingItemIDs.isEmpty else { return nil }
        return meal.totals
    }
}
