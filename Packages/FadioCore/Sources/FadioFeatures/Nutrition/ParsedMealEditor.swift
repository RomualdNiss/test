import Foundation

/// Un élément proposé par l'IA, modifiable avant l'enregistrement.
public struct EditableMealItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    /// Le poids, à préciser si l'IA ne l'a pas donné.
    public var grams: Double?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// L'aliment du catalogue reconnu : ses valeurs seront calculées par le serveur.
    public var foodItemId: FlexibleID?
    public var quantity: Double?
    public var quantityUnit: String?
    /// Décoché : l'élément ne sera pas ajouté.
    public var isIncluded: Bool

    public init(id: UUID = UUID(), name: String, grams: Double?, kcal: Double?, protein: Double? = nil, carbs: Double? = nil,
                fat: Double? = nil, foodItemId: FlexibleID? = nil, quantity: Double? = nil, quantityUnit: String? = nil,
                isIncluded: Bool = true) {
        self.id = id
        self.name = name
        self.grams = grams
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.foodItemId = foodItemId
        self.quantity = quantity
        self.quantityUnit = quantityUnit
        self.isIncluded = isIncluded
    }

    public init(parsed: ParsedMealItem) {
        self.init(name: parsed.name, grams: parsed.grams, kcal: parsed.nutrition.kcal, protein: parsed.nutrition.protein,
                  carbs: parsed.nutrition.carbs, fat: parsed.nutrition.fat, foodItemId: parsed.foodItemId,
                  quantity: parsed.quantity, quantityUnit: parsed.quantityUnit)
    }

    /// Prêt à enregistrer : un nom et un poids positif.
    public var isComplete: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (grams ?? 0) > 0 && (grams ?? 0) <= 10_000
    }

    /// Change le poids. Pour une saisie libre (estimation de l'IA ou de l'utilisateur), les valeurs
    /// suivent le poids proportionnellement ; un aliment du catalogue est recalculé par le serveur.
    public mutating func setGrams(_ newValue: Double?) {
        defer { grams = newValue }
        guard foodItemId == nil, let old = grams, old > 0, let newValue, newValue > 0 else { return }
        let factor = newValue / old
        func scale(_ value: Double?) -> Double? { value.map { ($0 * factor * 10).rounded() / 10 } }
        kcal = scale(kcal)
        protein = scale(protein)
        carbs = scale(carbs)
        fat = scale(fat)
    }

    /// L'élément à envoyer (nil s'il est incomplet).
    public var draft: MealItemDraft? {
        guard isComplete, let grams else { return nil }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let foodItemId { return .food(id: foodItemId, grams: grams, quantity: quantity, quantityUnit: quantityUnit) }
        return .freeform(name: cleanName, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }
}

/// La relecture d'une analyse IA : on corrige, coche, ajoute, puis on enregistre.
public struct ParsedMealEditor: Equatable, Sendable {
    public var items: [EditableMealItem]
    public var summary: String?

    public init(items: [EditableMealItem], summary: String? = nil) {
        self.items = items
        self.summary = summary
    }

    public init(parsed: ParsedMeal) {
        self.init(items: parsed.items.map(EditableMealItem.init(parsed:)), summary: parsed.summary)
    }

    public var includedItems: [EditableMealItem] { items.filter(\.isIncluded) }

    /// Les éléments cochés à qui il manque le poids ou le nom.
    public var incompleteItems: [EditableMealItem] { includedItems.filter { !$0.isComplete } }

    public var canSave: Bool { !includedItems.isEmpty && incompleteItems.isEmpty }

    /// Le total affiché des éléments cochés (estimation, avant enregistrement).
    public var estimatedKcal: Double {
        includedItems.compactMap(\.kcal).reduce(0, +)
    }

    public mutating func addEmptyItem() {
        items.append(EditableMealItem(name: "", grams: nil, kcal: nil))
    }

    public mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Les éléments à ajouter (avec leur nom, pour le libellé de la file).
    public var sources: [NutritionWrites.ItemSource] {
        includedItems.compactMap { item in item.draft.map { .draft($0, name: item.name) } }
    }

    /// Le total estimé des éléments cochés (kcal et macros). Une macro qu'aucun élément ne donne reste absente.
    public var estimatedTotals: NutritionValues {
        let included = includedItems
        func sum(_ value: (EditableMealItem) -> Double?) -> Double? {
            let known = included.compactMap(value)
            return known.isEmpty ? nil : known.reduce(0, +)
        }
        return NutritionValues(kcal: sum { $0.kcal }, protein: sum { $0.protein }, carbs: sum { $0.carbs }, fat: sum { $0.fat })
    }
}

extension EditableMealItem {
    /// Les valeurs estimées de l'élément (vide pour un aliment du catalogue : le serveur les calcule).
    public var nutrition: NutritionValues {
        NutritionValues(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    /// Au moins une macro est connue (sinon la ligne « P/G/L » n'est pas montrée).
    public var hasMacros: Bool { protein != nil || carbs != nil || fat != nil }
}
