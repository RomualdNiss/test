import Foundation

// Repères d'un produit scanné : Nutri-Score estimé et alertes douces. Le serveur ne rend pas le Nutri-Score
// officiel : on l'estime à partir des valeurs pour 100 g (barème 2023 des aliments solides, sans la part de fruits et
// légumes, inconnue ; boissons, huiles et viandes rouges ont chacune leur règle, qu'on n'applique pas). L'écran le dit (« estimé »).

public enum NutriScoreGrade: String, CaseIterable, Sendable {
    case a, b, c, d, e

    public var letter: String { rawValue.uppercased() }
}

public enum NutriScore {
    /// Les seuils (strictement au-dessus = un point de plus).
    static let energyKJ: [Double] = [335, 670, 1005, 1340, 1675, 2010, 2345, 2680, 3015, 3350]
    static let sugars: [Double] = [3.4, 6.8, 10, 14, 17, 20, 24, 27, 31, 34, 37, 41, 44, 48, 51]
    static let saturatedFat: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
    static let salt: [Double] = [0.2, 0.4, 0.6, 0.8, 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2, 2.4, 2.6, 2.8, 3, 3.2, 3.4, 3.6, 3.8, 4]
    static let fiber: [Double] = [3, 4.1, 5.2, 6.3, 7.4]
    static let protein: [Double] = [2.4, 4.8, 7.2, 9.6, 12, 14, 17]

    static func points(_ value: Double, _ thresholds: [Double]) -> Int {
        thresholds.filter { value > $0 }.count
    }

    /// Le score (plus bas = meilleur). Nil si l'énergie ou les nutriments « à limiter » sont tous inconnus.
    public static func score(of food: Food) -> Int? {
        guard let kcal = food.kcalPer100g,
              food.sugarPer100g != nil || food.saturatedFatPer100g != nil || food.sodiumMgPer100g != nil else { return nil }
        let negative = points(kcal * 4.184, energyKJ) + points(food.sugarPer100g ?? 0, sugars)
            + points(food.saturatedFatPer100g ?? 0, saturatedFat) + points((food.sodiumMgPer100g ?? 0) * 2.5 / 1000, salt)
        let fiberPoints = points(food.fiberPer100g ?? 0, fiber)
        let proteinPoints = points(food.proteinPer100g ?? 0, protein)
        // À partir de 11 points négatifs, les protéines ne comptent plus (fruits et légumes inconnus : 0).
        return negative >= 11 ? negative - fiberPoints : negative - fiberPoints - proteinPoints
    }

    public static func grade(of food: Food) -> NutriScoreGrade? {
        guard let score = score(of: food) else { return nil }
        switch score {
        case ...0: return .a
        case 1...2: return .b
        case 3...10: return .c
        case 11...18: return .d
        default: return .e
        }
    }
}

/// Une alerte douce : « assez sucré », jamais un interdit.
public enum FoodAlert: String, CaseIterable, Sendable {
    case sugar, saturatedFat, salt

    /// Les seuils « élevé » pour 100 g (repères des étiquettes nutritionnelles) : sucres 22,5 g, AG saturés 5 g,
    /// sel 1,5 g (sodium 600 mg).
    public static func alerts(for food: Food) -> [FoodAlert] {
        var result: [FoodAlert] = []
        if (food.sugarPer100g ?? 0) > 22.5 { result.append(.sugar) }
        if (food.saturatedFatPer100g ?? 0) > 5 { result.append(.saturatedFat) }
        if (food.sodiumMgPer100g ?? 0) > 600 { result.append(.salt) }
        return result
    }

    /// Les grammes concernés pour une portion (le sel est déduit du sodium).
    public func grams(in values: NutritionValues) -> Double {
        switch self {
        case .sugar: return max(values.sugar ?? 0, 0)
        case .saturatedFat: return max(values.saturatedFat ?? 0, 0)
        case .salt: return max(values.sodiumMg ?? 0, 0) * 2.5 / 1000
        }
    }
}

// MARK: - Boissons rapides

/// Les boissons en un geste. Café, thé et soda zéro comptent dans l'eau ; jus et alcool comptent dans les
/// calories, l'alcool jamais dans l'eau.
public enum QuickDrink: String, CaseIterable, Sendable {
    case coffee, tea, orangeJuice, beer, redWine, zeroSoda

    /// Le volume servi, en centilitres.
    public var centiliters: Double {
        switch self {
        case .coffee: return 15
        case .tea: return 25
        case .orangeJuice: return 20
        case .beer: return 33
        case .redWine: return 12
        case .zeroSoda: return 33
        }
    }

    public var kcal: Double {
        switch self {
        case .coffee, .tea: return 2
        case .orangeJuice: return 90
        case .beer: return 140
        case .redWine: return 85
        case .zeroSoda: return 1
        }
    }

    public var carbs: Double {
        switch self {
        case .orangeJuice: return 20
        case .beer: return 11
        case .redWine: return 1
        case .coffee, .tea, .zeroSoda: return 0
        }
    }

    public var isAlcohol: Bool { self == .beer || self == .redWine }

    /// L'eau comptée, en litres (0 pour le jus et l'alcool).
    public var waterLiters: Double {
        switch self {
        case .coffee, .tea, .zeroSoda: return centiliters / 100
        case .orangeJuice, .beer, .redWine: return 0
        }
    }

    /// Compte dans les calories du jour (un élément de repas) : au moins 5 kcal.
    public var countsAsCalories: Bool { kcal >= 5 }

    /// L'élément de repas à ajouter (nom traduit par l'app), nil si la boisson ne compte pas dans les calories.
    public func mealItem(name: String) -> ReadyItem? {
        guard countsAsCalories else { return nil }
        let values = NutritionValues(kcal: kcal, protein: 0, carbs: carbs, fat: 0)
        let draft = MealItemDraft.freeform(name: name, grams: centiliters * 10, kcal: kcal, protein: 0, carbs: carbs, fat: 0)
        return ReadyItem(draft: draft, name: name, nutrition: values)
    }
}
