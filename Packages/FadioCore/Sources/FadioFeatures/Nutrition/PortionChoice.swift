import Foundation

/// Comment l'utilisateur dose un aliment : en grammes, ou en portions de l'aliment.
public enum PortionUnit: Hashable, Sendable {
    case grams
    case portion(Portion)

    public var label: String? {
        if case .portion(let portion) = self { return portion.label }
        return nil
    }
}

/// La quantité choisie pour un aliment. Les valeurs nutritionnelles qui en découlent ne servent qu'à
/// l'aperçu avant l'ajout : une fois enregistré, l'élément porte celles calculées par le serveur.
public struct PortionChoice: Hashable, Sendable {
    public var unit: PortionUnit
    public var quantity: Double

    public init(unit: PortionUnit, quantity: Double) {
        self.unit = unit
        self.quantity = quantity
    }

    /// Le choix proposé d'emblée : la dernière quantité utilisée, sinon la première portion, sinon 100 g.
    public static func initial(for food: Food, lastGrams: Double? = nil) -> PortionChoice {
        if let lastGrams, lastGrams > 0 { return PortionChoice(unit: .grams, quantity: lastGrams.rounded()) }
        if let first = food.suggestedPortions.first { return PortionChoice(unit: .portion(first), quantity: 1) }
        return PortionChoice(unit: .grams, quantity: 100)
    }

    /// Les unités génériques du serveur (« 1 serving »), sans nom de portion à montrer.
    static let genericUnits: Set<String> = ["serving", "portion", "portions", "servings"]
    static let weightUnits: Set<String> = ["g", "gram", "grams", "gramme", "grammes"]

    /// La quantité d'un élément déjà noté, telle qu'elle a été saisie : « 2 portions » reste en portions.
    public static func recorded(_ item: MealItem, food: Food) -> PortionChoice {
        let grams = item.grams ?? 100
        guard let quantity = item.quantity, quantity > 0, grams > 0,
              let unit = item.quantityUnit?.trimmingCharacters(in: .whitespaces), !unit.isEmpty,
              !weightUnits.contains(unit.lowercased()) else { return PortionChoice(unit: .grams, quantity: grams.rounded()) }
        let each = grams / quantity
        if let known = food.suggestedPortions.first(where: { $0.label == unit && abs($0.grams - each) < 0.5 }) {
            return PortionChoice(unit: .portion(known), quantity: quantity)
        }
        guard genericUnits.contains(unit.lowercased()) else {
            // Une unité de volume (ml, cl…) ou inconnue : les grammes font foi.
            return PortionChoice(unit: .grams, quantity: grams.rounded())
        }
        if let known = food.suggestedPortions.first(where: { abs($0.grams - each) < 0.5 }) {
            return PortionChoice(unit: .portion(known), quantity: quantity)
        }
        return PortionChoice(unit: .portion(Portion(label: "portion", grams: each)), quantity: quantity)
    }

    /// L'unité à enregistrer avec la quantité (« g » en grammes, pour remplacer une ancienne portion).
    public var unitForServer: String { unit.label ?? "g" }

    /// Les unités possibles pour cet aliment : grammes, puis ses portions.
    public static func units(for food: Food) -> [PortionUnit] {
        [.grams] + food.suggestedPortions.map(PortionUnit.portion)
    }

    public var grams: Double {
        switch unit {
        case .grams: return quantity
        case .portion(let portion): return portion.grams(quantity: quantity)
        }
    }

    public var isValid: Bool { quantity.isFinite && quantity > 0 && grams > 0 && grams <= 10_000 }

    /// Le pas d'un bouton ± : 10 g en grammes, une demi-portion sinon.
    public var step: Double {
        if case .grams = unit { return 10 }
        return 0.5
    }

    /// Les doses proposées en un geste, en grammes. En portions, − et + suffisent.
    public var quickAmounts: [Double] {
        if case .grams = unit { return [50, 100, 150, 200] }
        return []
    }

    /// La plus grande quantité qui reste valable (10 kg), calée sur le pas.
    private var maxQuantity: Double {
        guard case .portion(let portion) = unit, portion.grams > 0 else { return 10_000 }
        return max((10_000 / portion.grams / step).rounded(.down) * step, step)
    }

    /// `times` : plusieurs pas d'un coup, quand on garde le doigt appuyé.
    public mutating func increment(times: Int = 1) {
        quantity = min((quantity + step * Double(times)).rounded(toMultipleOf: step), maxQuantity)
    }

    public mutating func decrement(times: Int = 1) {
        let next = (quantity - step * Double(times)).rounded(toMultipleOf: step)
        quantity = max(next, step)
    }

    /// Change d'unité en gardant à peu près le même poids.
    public mutating func switchUnit(to newUnit: PortionUnit) {
        let currentGrams = grams
        unit = newUnit
        switch newUnit {
        case .grams:
            quantity = max(currentGrams.rounded(), 1)
        case .portion(let portion):
            let raw = portion.grams > 0 ? currentGrams / portion.grams : 1
            quantity = max((raw * 2).rounded() / 2, 0.5)
        }
    }

    /// L'aperçu (affichage seulement) des valeurs pour cette quantité.
    public func preview(of food: Food) -> NutritionValues { food.nutrition(forGrams: grams) }

    /// L'élément à envoyer pour un aliment qui a un identifiant.
    public func draft(for food: Food) -> MealItemDraft? {
        guard let id = food.id, isValid else { return nil }
        return .food(id: id, grams: grams, quantity: quantity, quantityUnit: unit.label)
    }
}

extension Double {
    func rounded(toMultipleOf step: Double) -> Double {
        guard step > 0 else { return self }
        return (self / step).rounded() * step
    }
}
