import Foundation

/// Un aliment fréquent, prêt à être ajouté d'un tap depuis le widget Repas rapide.
public struct QuickFood: Codable, Equatable, Identifiable, Sendable {
    public var foodID: FlexibleID
    public var name: String
    /// La portion habituelle : la dernière quantité mangée, sinon la première portion de la fiche.
    public var grams: Double
    public var quantity: Double?
    public var unit: String?
    public var kcal: Double?
    public var protein: Double?

    public var id: String { foodID.rawValue }

    public init(foodID: FlexibleID, name: String, grams: Double, quantity: Double? = nil, unit: String? = nil,
                kcal: Double? = nil, protein: Double? = nil) {
        self.foodID = foodID
        self.name = name
        self.grams = grams
        self.quantity = quantity
        self.unit = unit
        self.kcal = kcal
        self.protein = protein
    }

    /// Nil si l'aliment n'est pas encore au catalogue (il faudrait d'abord le créer).
    public init?(_ history: FoodHistoryItem) {
        guard let id = history.food.id, let ready = NutritionCopy.ready(history) else { return nil }
        self.init(foodID: id, name: ready.name, grams: ready.draft.grams, quantity: ready.draft.quantity,
                  unit: ready.draft.quantityUnit, kcal: ready.nutrition.kcal, protein: ready.nutrition.protein)
    }

    public var source: NutritionWrites.ItemSource {
        .draft(.food(id: foodID, grams: grams, quantity: quantity, quantityUnit: unit), name: name)
    }
}

/// Ce que lit le widget Repas rapide.
public struct QuickFoodsSnapshot: Codable, Equatable, Sendable {
    public struct Added: Codable, Equatable, Sendable {
        public var name: String
        public var at: Date

        public init(name: String, at: Date) {
            self.name = name
            self.at = at
        }
    }

    public static let fileName = "quick-foods.json"
    /// Assez pour le widget moyen ; le petit montre les premiers.
    public static let limit = 6
    /// Combien de temps le widget dit « Skyr ajouté ».
    public static let addedDuration: TimeInterval = 5 * 60

    public var foods: [QuickFood]
    public var lastAdded: Added?

    public init(foods: [QuickFood] = [], lastAdded: Added? = nil) {
        self.foods = foods
        self.lastAdded = lastAdded
    }

    public static func file(in directory: URL) -> SurfaceFile<QuickFoodsSnapshot> {
        SurfaceFile(directory: directory, name: fileName)
    }

    /// Les aliments les plus mangés, sans doublon.
    public static func foods(from history: [FoodHistoryItem]) -> [QuickFood] {
        var seen = Set<String>()
        return Array(history.sorted { ($0.count ?? 0) > ($1.count ?? 0) }
            .compactMap(QuickFood.init(_:))
            .filter { seen.insert($0.id).inserted }
            .prefix(limit))
    }

    /// Le dernier ajout, tant qu'il vaut la peine d'être rappelé.
    public func added(at date: Date) -> Added? {
        guard let lastAdded else { return nil }
        let age = date.timeIntervalSince(lastAdded.at)
        return age >= 0 && age < Self.addedDuration ? lastAdded : nil
    }
}

/// Les aliments ajoutés depuis le widget, notés sur disque avant l'envoi (comme `WaterInbox`) :
/// rien n'est perdu si iOS suspend l'app juste après le tap.
public struct FoodInbox: Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var food: QuickFood
        /// L'instant du geste : il décide du jour et du moment du repas, même envoyé plus tard.
        public var at: Date

        public init(id: UUID = UUID(), food: QuickFood, at: Date) {
            self.id = id
            self.food = food
            self.at = at
        }
    }

    public static let fileName = "food-inbox.json"
    private let file: SurfaceFile<[Entry]>

    public init(directory: URL) {
        file = SurfaceFile(directory: directory, name: Self.fileName)
    }

    public func entries() -> [Entry] { file.load() ?? [] }
    public func add(_ entry: Entry) throws { try file.save(entries() + [entry]) }
    public func remove(_ id: UUID) throws { try file.save(entries().filter { $0.id != id }) }
    public func clear() { file.clear() }
}

/// Ajoute des aliments au bon repas sans écran : le moment est deviné à l'heure du geste, le repas du moment
/// est réutilisé s'il existe déjà.
@MainActor
public final class QuickMealWriter {
    /// Les repas créés ici (« jour|moment » → identifiant, parfois encore local) : deux ajouts rapprochés,
    /// hors ligne, vont dans le même repas.
    private var created: [String: String] = [:]

    public init() {}

    /// Rend le moment du repas choisi (« lunch »).
    @discardableResult
    public func add(_ sources: [NutritionWrites.ItemSource], at date: Date, context: FadioContext,
                    labels: NutritionWrites.Labels = .init()) async throws -> String {
        let day = context.day(for: date)
        let settings: Fresh<UserSettings>? = try? await context.reader.fetch(Endpoints.settings())
        let hour = context.calendar.component(.hour, from: date)
        let slot = MealSlots.guess(hour: hour, slots: settings?.value.resolvedMealSlots ?? [])
        let key = "\(day.rawValue)|\(slot)"
        let target: NutritionWrites.MealTarget
        if let known = created[key] {
            target = .existing(id: known)
        } else {
            let meals: Fresh<LenientList<Meal>>? = try? await context.reader.fetch(Endpoints.meals(on: day))
            let meal = meals?.value.items.first { $0.mealSlotKey == slot && ($0.day ?? day) == day }
            target = meal.map { .existing(id: $0.id.rawValue) } ?? .new(MealDraft(date: day, mealSlotKey: slot))
        }
        let plan = try NutritionWrites.addItems(sources, to: target, labels: labels)
        if case .new = target { created[key] = plan.mealID }
        try await context.enqueue(plan)
        return slot
    }

    /// Autre compte, ou file vidée avec succès : le serveur sait tout.
    public func forgetCreatedMeals() { created = [:] }
}
