import Foundation

/// Une écriture préparée, à mettre dans la file dans l'ordre.
public struct PlannedWrite: Sendable {
    public let request: APIRequest
    public let label: String?
    public let produces: PendingWrite.Produces?

    public init(request: APIRequest, label: String?, produces: PendingWrite.Produces? = nil) {
        self.request = request
        self.label = label
        self.produces = produces
    }
}

/// Construit les écritures chaînées de la nutrition : repas créé hors ligne (identifiant local),
/// puis éléments qui citent cet identifiant ; aliment Open Food Facts copié avant d'être utilisé.
public enum NutritionWrites {
    /// Hypothèse (forme non documentée) : la création d'un aliment rend `{"food":{"id":…}}`.
    public static let createdFoodIDPointer = "/food/id"

    /// Le repas visé : déjà connu (identifiant serveur ou local), ou à créer.
    public enum MealTarget: Equatable, Sendable {
        case existing(id: String)
        case new(MealDraft)
    }

    /// Le résultat : les écritures, l'identifiant du repas (serveur ou local) et ceux des éléments créés.
    public struct Plan: Sendable {
        public var writes: [PlannedWrite]
        public var mealID: String
        public var itemIDs: [LocalID]
    }

    /// Un élément à ajouter : un aliment (avec ou sans identifiant) ou un brouillon prêt.
    public enum ItemSource: Sendable {
        /// Un aliment du catalogue (ou d'Open Food Facts, copié d'abord s'il n'a pas d'identifiant).
        case food(Food, grams: Double, quantity: Double?, unit: String?)
        case draft(MealItemDraft, name: String)
    }

    /// Prépare l'ajout de `items` au repas `target`. Si le repas est nouveau, il est créé d'abord.
    public static func addItems(_ items: [ItemSource], to target: MealTarget,
                                labels: Labels = .init()) throws -> Plan {
        var writes: [PlannedWrite] = []
        let mealID: String
        switch target {
        case .existing(let id):
            mealID = id
        case .new(let draft):
            let local = LocalID()
            writes.append(PlannedWrite(request: try Endpoints.createMeal(draft), label: labels.createMeal(draft.mealSlotKey),
                                       produces: .init(localID: local, jsonPointer: Endpoints.createdMealIDPointer)))
            mealID = local.rawValue
        }
        var itemIDs: [LocalID] = []
        for item in items {
            let draft: MealItemDraft
            let name: String
            switch item {
            case let .food(food, grams, quantity, unit):
                name = food.name
                if let id = food.id {
                    draft = .food(id: id, grams: grams, quantity: quantity, quantityUnit: unit)
                } else {
                    let foodLocal = LocalID()
                    let copy = FoodDraft(copying: food)
                    writes.append(PlannedWrite(request: try Endpoints.createFood(copy), label: labels.createFood(food.name),
                                               produces: .init(localID: foodLocal, jsonPointer: createdFoodIDPointer)))
                    draft = .food(id: FlexibleID(foodLocal.rawValue), grams: grams, quantity: quantity, quantityUnit: unit)
                }
            case let .draft(ready, readyName):
                draft = ready
                name = readyName
            }
            let itemLocal = LocalID()
            writes.append(PlannedWrite(request: try Endpoints.addMealItem(mealID: mealID, draft), label: labels.addItem(name),
                                       produces: .init(localID: itemLocal, jsonPointer: Endpoints.createdMealItemIDPointer)))
            itemIDs.append(itemLocal)
        }
        return Plan(writes: writes, mealID: mealID, itemIDs: itemIDs)
    }

    /// Les textes montrés pour une écriture refusée (fournis par l'app, déjà traduits).
    public struct Labels: Sendable {
        public var createMeal: @Sendable (String) -> String
        public var createFood: @Sendable (String) -> String
        public var addItem: @Sendable (String) -> String
        public var removeItem: @Sendable (String) -> String

        public init(createMeal: @escaping @Sendable (String) -> String = { "meal \($0)" },
                    createFood: @escaping @Sendable (String) -> String = { "food \($0)" },
                    addItem: @escaping @Sendable (String) -> String = { $0 },
                    removeItem: @escaping @Sendable (String) -> String = { $0 }) {
            self.createMeal = createMeal
            self.createFood = createFood
            self.addItem = addItem
            self.removeItem = removeItem
        }
    }
}

public extension FadioContext {
    /// Met les écritures d'un plan dans la file, dans l'ordre.
    func enqueue(_ plan: NutritionWrites.Plan) async throws {
        for write in plan.writes {
            try await writer.enqueue(write.request, label: write.label, produces: write.produces)
        }
    }
}
