import Foundation

// Les valeurs nutritionnelles d'un aliment sont pour 100 g. Un élément de repas s'enregistre en grammes
// (`grams = portion.grams × quantité`) ; les valeurs d'un élément enregistré viennent du serveur.

// MARK: - Valeurs

/// Des valeurs nutritionnelles (kcal, g ; sodium en mg).
public struct NutritionValues: Codable, Equatable, Sendable {
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?
    public var sugar: Double?
    public var saturatedFat: Double?
    public var sodiumMg: Double?

    public init(kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, fiber: Double? = nil,
                sugar: Double? = nil, saturatedFat: Double? = nil, sodiumMg: Double? = nil) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
        self.sugar = sugar
        self.saturatedFat = saturatedFat
        self.sodiumMg = sodiumMg
    }

    private enum CodingKeys: String, CodingKey { case kcal, protein, carbs, fat, fiber, sugar, saturatedFat, sodiumMg }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        func first(_ names: String...) -> Double? { names.lazy.compactMap { c.lenientDouble(LenientKey($0)) }.first }
        kcal = first("kcal", "calories", "kcalIn")
        protein = first("protein", "proteins", "p")
        carbs = first("carbs", "carbohydrates", "c")
        fat = first("fat", "fats", "lipids", "f")
        fiber = first("fiber")
        sugar = first("sugar")
        saturatedFat = first("saturatedFat")
        sodiumMg = first("sodiumMg")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(kcal, forKey: .kcal)
        try c.encodeIfPresent(protein, forKey: .protein)
        try c.encodeIfPresent(carbs, forKey: .carbs)
        try c.encodeIfPresent(fat, forKey: .fat)
        try c.encodeIfPresent(fiber, forKey: .fiber)
        try c.encodeIfPresent(sugar, forKey: .sugar)
        try c.encodeIfPresent(saturatedFat, forKey: .saturatedFat)
        try c.encodeIfPresent(sodiumMg, forKey: .sodiumMg)
    }

    /// Additionne pour l'affichage (un total absent compte pour zéro dès qu'un autre est présent).
    public static func + (lhs: NutritionValues, rhs: NutritionValues) -> NutritionValues {
        func add(_ a: Double?, _ b: Double?) -> Double? { a == nil && b == nil ? nil : (a ?? 0) + (b ?? 0) }
        return NutritionValues(kcal: add(lhs.kcal, rhs.kcal), protein: add(lhs.protein, rhs.protein),
                               carbs: add(lhs.carbs, rhs.carbs), fat: add(lhs.fat, rhs.fat),
                               fiber: add(lhs.fiber, rhs.fiber), sugar: add(lhs.sugar, rhs.sugar),
                               saturatedFat: add(lhs.saturatedFat, rhs.saturatedFat),
                               sodiumMg: add(lhs.sodiumMg, rhs.sodiumMg))
    }
}

/// Une portion nommée d'un aliment (`{ label: "pot", grams: 150 }`).
public struct Portion: Codable, Equatable, Hashable, Sendable {
    public var label: String
    public var grams: Double

    public init(label: String, grams: Double) {
        self.label = label
        self.grams = grams
    }

    private enum CodingKeys: String, CodingKey { case label, grams }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let grams = c.lenientDouble(.grams) else {
            throw DecodingError.keyNotFound(CodingKeys.grams, .init(codingPath: c.codingPath, debugDescription: "grams manquant"))
        }
        self.grams = grams
        label = c.lenientString(.label) ?? ""
    }

    /// Le poids de `quantity` portions : `grams × quantity` (jamais négatif).
    public func grams(quantity: Double) -> Double {
        guard quantity.isFinite, quantity > 0 else { return 0 }
        return grams * quantity
    }
}

/// D'où vient un aliment.
public enum FoodSource: String, Codable, CaseIterable, Sendable { case manual, openfoodfacts, recipe }

// MARK: - Aliments

/// Un aliment du catalogue commun, un de mes aliments, ou un résultat Open Food Facts (souvent sans `id`).
public struct Food: Decodable, Equatable, Sendable {
    public var id: FlexibleID?
    public var name: String
    public var brand: String?
    public var barcode: String?
    public var kcalPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    public var fiberPer100g: Double?
    public var sugarPer100g: Double?
    public var saturatedFatPer100g: Double?
    public var sodiumMgPer100g: Double?
    public var servingSizeG: Double?
    public var portions: [Portion]
    public var source: String?
    public var forkedFromFoodId: FlexibleID?
    public var imageUrl: String?
    /// Le propriétaire, pour un aliment perso (absent pour le catalogue commun).
    public var userId: String?

    public init(id: FlexibleID? = nil, name: String, brand: String? = nil, kcalPer100g: Double? = nil,
                proteinPer100g: Double? = nil, carbsPer100g: Double? = nil, fatPer100g: Double? = nil,
                servingSizeG: Double? = nil, portions: [Portion] = [], barcode: String? = nil, source: String? = nil) {
        self.id = id
        self.name = name
        self.brand = brand
        self.kcalPer100g = kcalPer100g
        self.proteinPer100g = proteinPer100g
        self.carbsPer100g = carbsPer100g
        self.fatPer100g = fatPer100g
        self.servingSizeG = servingSizeG
        self.portions = portions
        self.barcode = barcode
        self.source = source
    }

    public var sourceValue: FoodSource? { source.flatMap(FoodSource.init(rawValue:)) }

    /// Une clé stable pour une liste, même sans `id` (résultat Open Food Facts).
    public var stableKey: String {
        if let id { return "id:\(id.rawValue)" }
        if let barcode { return "barcode:\(barcode)" }
        return "name:\(name)|\(brand ?? "")"
    }

    /// Les portions proposées : celles de l'aliment, sinon sa portion habituelle (`servingSizeG`).
    public var suggestedPortions: [Portion] {
        if !portions.isEmpty { return portions }
        if let servingSizeG, servingSizeG > 0 { return [Portion(label: "portion", grams: servingSizeG)] }
        return []
    }

    /// Les valeurs pour `grams` grammes, à partir des valeurs pour 100 g. Sert à l'aperçu avant l'ajout :
    /// une fois l'élément enregistré, les valeurs qui font foi sont celles du serveur.
    public func nutrition(forGrams grams: Double) -> NutritionValues {
        let factor = grams.isFinite && grams > 0 ? grams / 100 : 0
        func scale(_ value: Double?) -> Double? { value.map { $0 * factor } }
        return NutritionValues(kcal: scale(kcalPer100g), protein: scale(proteinPer100g), carbs: scale(carbsPer100g),
                               fat: scale(fatPer100g), fiber: scale(fiberPer100g), sugar: scale(sugarPer100g),
                               saturatedFat: scale(saturatedFatPer100g), sodiumMg: scale(sodiumMgPer100g))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        func d(_ name: String) -> Double? { c.lenientDouble(LenientKey(name)) }
        func s(_ name: String) -> String? { c.lenientString(LenientKey(name)) }
        guard let name = s("name") ?? s("productName") else {
            throw DecodingError.keyNotFound(LenientKey("name"), .init(codingPath: c.codingPath, debugDescription: "name manquant"))
        }
        self.name = name
        id = c.lenient(FlexibleID.self, LenientKey("id")) ?? c.lenient(FlexibleID.self, LenientKey("foodItemId"))
        brand = s("brand")
        barcode = s("barcode")
        kcalPer100g = d("kcalPer100g")
        proteinPer100g = d("proteinPer100g")
        carbsPer100g = d("carbsPer100g")
        fatPer100g = d("fatPer100g")
        fiberPer100g = d("fiberPer100g")
        sugarPer100g = d("sugarPer100g")
        saturatedFatPer100g = d("saturatedFatPer100g")
        sodiumMgPer100g = d("sodiumMgPer100g")
        servingSizeG = d("servingSizeG")
        portions = c.lenient(LenientList<Portion>.self, LenientKey("portions"))?.items ?? []
        source = s("source")
        forkedFromFoodId = c.lenient(FlexibleID.self, LenientKey("forkedFromFoodId"))
        imageUrl = s("imageUrl")
        userId = s("userId") ?? s("createdBy")
    }
}

/// Réponse des recherches (`/nutrition/foods/search`, `/external-search`) : `{ foods, source }`.
public struct FoodSearchResult: Decodable, Equatable, Sendable {
    public var foods: [Food]
    public var source: String?

    public init(from decoder: Decoder) throws {
        foods = try LenientList<Food>(from: decoder).items
        let c = try? decoder.container(keyedBy: LenientKey.self)
        source = c?.lenientString(LenientKey("source"))
    }
}

/// Réponse de `/nutrition/foods/barcode/:barcode`. Hypothèse (forme non documentée) : l'aliment
/// à plat ou sous `food`, avec `source` et `found` facultatifs ; un 404 veut dire « inconnu ».
public struct BarcodeLookupResult: Decodable, Equatable, Sendable {
    public var food: Food?
    public var source: String?

    public var found: Bool { food != nil }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        source = c.lenientString(LenientKey("source"))
        if c.lenientBool(LenientKey("found")) == false {
            food = nil
        } else if let nested = c.lenient(Food.self, LenientKey("food")) {
            food = nested
        } else {
            food = try? Food(from: decoder)
        }
    }
}

public enum FoodHistorySort: String, Sendable { case recent, frequent }

/// Un aliment récent ou fréquent. Hypothèse : l'aliment sous `food` ou à plat, avec un compteur
/// (`count`/`uses`) et une dernière utilisation (`lastUsedAt`) facultatifs.
public struct FoodHistoryItem: Decodable, Equatable, Sendable {
    public var food: Food
    public var count: Int?
    public var lastUsedAt: String?
    /// Les derniers grammes utilisés, si le serveur les donne (pour proposer la même quantité).
    public var lastGrams: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        food = try c.lenient(Food.self, LenientKey("food")) ?? Food(from: decoder)
        count = ["useCount", "count", "uses", "timesUsed"].lazy.compactMap { c.lenientInt(LenientKey($0)) }.first
        lastUsedAt = ["lastUsedAt", "lastUsed", "usedAt"].lazy.compactMap { c.lenientString(LenientKey($0)) }.first
        lastGrams = ["lastGrams", "grams"].lazy.compactMap { c.lenientDouble(LenientKey($0)) }.first
    }
}

/// Corps de `POST /nutrition/foods` (aliment perso). 8 portions au plus.
public struct FoodDraft: Encodable, Equatable, Sendable {
    public static let maxPortions = 8

    public var name: String
    public var brand: String?
    public var barcode: String?
    public var kcalPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    public var fiberPer100g: Double?
    public var sugarPer100g: Double?
    public var saturatedFatPer100g: Double?
    public var sodiumMgPer100g: Double?
    public var servingSizeG: Double?
    public var portions: [Portion]?
    public var source: FoodSource?
    public var forkedFromFoodId: FlexibleID?

    public init(name: String, brand: String? = nil, kcalPer100g: Double?, proteinPer100g: Double? = nil,
                carbsPer100g: Double? = nil, fatPer100g: Double? = nil, servingSizeG: Double? = nil,
                portions: [Portion]? = nil, barcode: String? = nil, source: FoodSource? = nil,
                forkedFromFoodId: FlexibleID? = nil) {
        self.name = name
        self.brand = brand
        self.kcalPer100g = kcalPer100g
        self.proteinPer100g = proteinPer100g
        self.carbsPer100g = carbsPer100g
        self.fatPer100g = fatPer100g
        self.servingSizeG = servingSizeG
        self.portions = portions
        self.barcode = barcode
        self.source = source
        self.forkedFromFoodId = forkedFromFoodId
    }

    /// Un aliment perso copié d'un aliment trouvé (Open Food Facts, catalogue).
    public init(copying food: Food) {
        self.init(name: food.name, brand: food.brand, kcalPer100g: food.kcalPer100g, proteinPer100g: food.proteinPer100g,
                  carbsPer100g: food.carbsPer100g, fatPer100g: food.fatPer100g, servingSizeG: food.servingSizeG,
                  portions: food.portions.isEmpty ? nil : Array(food.portions.prefix(Self.maxPortions)),
                  barcode: food.barcode, source: food.sourceValue ?? .manual, forkedFromFoodId: food.id)
        fiberPer100g = food.fiberPer100g
        sugarPer100g = food.sugarPer100g
        saturatedFatPer100g = food.saturatedFatPer100g
        sodiumMgPer100g = food.sodiumMgPer100g
    }
}

/// Corps de `PATCH /nutrition/foods/:id` : seuls les champs non nuls partent.
public struct FoodPatch: Encodable, Equatable, Sendable {
    public var name: String?
    public var brand: String?
    public var barcode: String?
    public var kcalPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    public var fiberPer100g: Double?
    public var sugarPer100g: Double?
    public var saturatedFatPer100g: Double?
    public var sodiumMgPer100g: Double?
    public var servingSizeG: Double?
    public var portions: [Portion]?
    /// Pour un aliment qui est une recette.
    public var ingredients: [RecipeIngredientInput]?

    public init(name: String? = nil, brand: String? = nil, kcalPer100g: Double? = nil, proteinPer100g: Double? = nil,
                carbsPer100g: Double? = nil, fatPer100g: Double? = nil, servingSizeG: Double? = nil,
                portions: [Portion]? = nil, ingredients: [RecipeIngredientInput]? = nil) {
        self.name = name
        self.brand = brand
        self.kcalPer100g = kcalPer100g
        self.proteinPer100g = proteinPer100g
        self.carbsPer100g = carbsPer100g
        self.fatPer100g = fatPer100g
        self.servingSizeG = servingSizeG
        self.portions = portions
        self.ingredients = ingredients
    }
}

// MARK: - Recettes

/// Un ingrédient de recette. Hypothèse : `quantity` est en grammes.
public struct RecipeIngredient: Decodable, Equatable, Sendable {
    public var foodItemId: FlexibleID?
    public var quantity: Double?
    public var name: String?
    public var food: Food?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        foodItemId = c.lenient(FlexibleID.self, LenientKey("foodItemId")) ?? c.lenient(FlexibleID.self, LenientKey("foodId"))
        quantity = c.lenientDouble(LenientKey("quantity")) ?? c.lenientDouble(LenientKey("grams"))
        food = c.lenient(Food.self, LenientKey("food"))
        name = c.lenientString(LenientKey("name")) ?? food?.name
    }
}

/// Une recette : un aliment composé (valeurs pour 100 g calculées par le serveur).
public struct Recipe: Decodable, Equatable, Sendable {
    public var id: FlexibleID
    public var name: String
    public var servings: Double?
    public var ingredients: [RecipeIngredient]
    public var kcalPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    public var portions: [Portion]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        guard let id = c.lenient(FlexibleID.self, LenientKey("id")) else {
            throw DecodingError.keyNotFound(LenientKey("id"), .init(codingPath: c.codingPath, debugDescription: "id manquant"))
        }
        self.id = id
        name = c.lenientString(LenientKey("name")) ?? ""
        servings = c.lenientDouble(LenientKey("servings"))
        ingredients = c.lenient(LenientList<RecipeIngredient>.self, LenientKey("ingredients"))?.items ?? []
        kcalPer100g = c.lenientDouble(LenientKey("kcalPer100g"))
        proteinPer100g = c.lenientDouble(LenientKey("proteinPer100g"))
        carbsPer100g = c.lenientDouble(LenientKey("carbsPer100g"))
        fatPer100g = c.lenientDouble(LenientKey("fatPer100g"))
        portions = c.lenient(LenientList<Portion>.self, LenientKey("portions"))?.items ?? []
    }
}

/// Un ingrédient à envoyer (`quantity` en grammes, hypothèse).
public struct RecipeIngredientInput: Encodable, Equatable, Sendable {
    public var foodItemId: FlexibleID
    public var quantity: Double

    public init(foodItemId: FlexibleID, quantity: Double) {
        self.foodItemId = foodItemId
        self.quantity = quantity
    }
}

/// Corps de `POST /nutrition/recipes`.
public struct RecipeDraft: Encodable, Equatable, Sendable {
    public var name: String
    public var servings: Double?
    public var ingredients: [RecipeIngredientInput]

    public init(name: String, servings: Double? = nil, ingredients: [RecipeIngredientInput]) {
        self.name = name
        self.servings = servings
        self.ingredients = ingredients
    }
}

/// Corps de `PATCH /nutrition/recipes/:id` : seuls les champs non nuls partent.
public struct RecipePatch: Encodable, Equatable, Sendable {
    public var name: String?
    public var servings: Double?
    public var ingredients: [RecipeIngredientInput]?

    public init(name: String? = nil, servings: Double? = nil, ingredients: [RecipeIngredientInput]? = nil) {
        self.name = name
        self.servings = servings
        self.ingredients = ingredients
    }
}

// MARK: - Repas

/// Un élément de repas : grammes et valeurs enregistrés par le serveur.
public struct MealItem: Decodable, Equatable, Identifiable, Sendable {
    public var id: FlexibleID
    public var foodItemId: FlexibleID?
    public var name: String?
    public var brand: String?
    public var grams: Double?
    /// Ce que l'utilisateur a saisi (« 1 pot »), pour le réafficher.
    public var quantity: Double?
    public var quantityUnit: String?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// Fibres, sucres, AG saturés (g) et sodium (mg) enregistrés par le serveur pour cet élément.
    public var fiber: Double?
    public var sugar: Double?
    public var saturatedFat: Double?
    public var sodiumMg: Double?
    public var barcode: String?
    /// `food` (aliment du catalogue) ou `manual` (saisie libre).
    public var itemSource: String?
    /// La fiche complète de l'aliment (valeurs pour 100 g, portions), quand le serveur la joint.
    public var foodItem: Food?

    /// L'aliment pour 100 g : la fiche du serveur, sinon ce que l'élément enregistré permet de déduire.
    public var referenceFood: Food {
        if let foodItem { return foodItem }
        var food = Food(id: foodItemId, name: name ?? "", brand: brand, barcode: barcode)
        guard let grams, grams > 0 else { return food }
        func per100(_ value: Double?) -> Double? { value.map { $0 * 100 / grams } }
        food.kcalPer100g = per100(kcal)
        food.proteinPer100g = per100(protein)
        food.carbsPer100g = per100(carbs)
        food.fatPer100g = per100(fat)
        food.fiberPer100g = per100(fiber)
        food.sugarPer100g = per100(sugar)
        food.saturatedFatPer100g = per100(saturatedFat)
        food.sodiumMgPer100g = per100(sodiumMg)
        return food
    }

    public var nutrition: NutritionValues {
        NutritionValues(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar,
                        saturatedFat: saturatedFat, sodiumMg: sodiumMg)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        func d(_ name: String) -> Double? { c.lenientDouble(LenientKey(name)) }
        guard let id = c.lenient(FlexibleID.self, LenientKey("id")) else {
            throw DecodingError.keyNotFound(LenientKey("id"), .init(codingPath: c.codingPath, debugDescription: "id manquant"))
        }
        self.id = id
        foodItemId = c.lenient(FlexibleID.self, LenientKey("foodItemId"))
        name = c.lenientString(LenientKey("name"))
        brand = c.lenientString(LenientKey("brand"))
        grams = d("grams")
        quantity = d("quantity")
        quantityUnit = c.lenientString(LenientKey("quantityUnit"))
        kcal = d("kcal")
        protein = d("protein")
        carbs = d("carbs")
        fat = d("fat")
        fiber = d("fiber")
        sugar = d("sugar")
        saturatedFat = d("saturatedFat")
        sodiumMg = d("sodiumMg")
        barcode = c.lenientString(LenientKey("barcode"))
        itemSource = c.lenientString(LenientKey("itemSource"))
        foodItem = c.lenient(Food.self, LenientKey("foodItem"))
    }
}

/// Un repas et ses éléments.
public struct Meal: Decodable, Equatable, Identifiable, Sendable {
    public var id: FlexibleID
    public var date: String?
    public var mealSlotKey: String?
    public var name: String?
    public var notes: String?
    public var items: [MealItem]
    /// Les totaux du repas s'ils sont rendus par le serveur.
    public var serverTotals: NutritionValues?
    /// L'heure du repas (`consumedAt`, sinon `createdAt`), horodatage ISO 8601.
    public var consumedAt: String?

    public var day: DayKey? { date.flatMap { DayKey(String($0.prefix(10))) } }

    /// Les totaux à afficher : ceux du serveur, sinon la somme des valeurs enregistrées des éléments.
    public var totals: NutritionValues {
        serverTotals ?? items.reduce(NutritionValues()) { $0 + $1.nutrition }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        guard let id = c.lenient(FlexibleID.self, LenientKey("id")) else {
            throw DecodingError.keyNotFound(LenientKey("id"), .init(codingPath: c.codingPath, debugDescription: "id manquant"))
        }
        self.id = id
        date = c.lenientString(LenientKey("date")) ?? c.lenientString(LenientKey("entryDate"))
        mealSlotKey = c.lenientString(LenientKey("mealSlotKey"))
        // « Meal » est le nom que le serveur donne à un repas créé sans nom : ce n'en est pas un.
        name = c.lenientString(LenientKey("name")).flatMap { $0 == "Meal" ? nil : $0 }
        notes = c.lenientString(LenientKey("notes"))
        items = c.lenient(LenientList<MealItem>.self, LenientKey("items"))?.items ?? []
        serverTotals = c.lenient(NutritionValues.self, LenientKey("totals"))
        consumedAt = c.lenientString(LenientKey("consumedAt")) ?? c.lenientString(LenientKey("createdAt"))
    }
}

/// Corps de `POST /nutrition/meals`.
public struct MealDraft: Encodable, Equatable, Sendable {
    public var date: DayKey
    public var mealSlotKey: String
    public var name: String?
    public var notes: String?

    public init(date: DayKey, mealSlotKey: String, name: String? = nil, notes: String? = nil) {
        self.date = date
        self.mealSlotKey = mealSlotKey
        self.name = name
        self.notes = notes
    }
}

/// Corps de `PATCH /nutrition/meals/:id` (nom, moment, date, notes).
public struct MealPatch: Encodable, Equatable, Sendable {
    public var date: DayKey?
    public var mealSlotKey: String?
    public var name: String?
    public var notes: String?

    public init(date: DayKey? = nil, mealSlotKey: String? = nil, name: String? = nil, notes: String? = nil) {
        self.date = date
        self.mealSlotKey = mealSlotKey
        self.name = name
        self.notes = notes
    }
}

/// Corps de `POST /nutrition/meals/:id/items` : un aliment du catalogue (`.food`) ou une saisie libre (`.freeform`).
/// `grams` fait foi pour le calcul.
public struct MealItemDraft: Encodable, Equatable, Sendable {
    public var foodItemId: FlexibleID?
    public var grams: Double
    public var quantity: Double?
    public var quantityUnit: String?
    public var name: String?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// Valeurs secondaires d'une saisie libre (copie d'un repas, favori) : acceptées par le serveur.
    public var saturatedFat: Double?
    public var fiber: Double?
    public var sugar: Double?
    public var sodiumMg: Double?

    /// Un aliment du catalogue, en grammes (avec ce que l'utilisateur a saisi, pour le réafficher).
    public static func food(id: FlexibleID, grams: Double, quantity: Double? = nil, quantityUnit: String? = nil) -> MealItemDraft {
        MealItemDraft(foodItemId: id, grams: grams, quantity: quantity, quantityUnit: quantityUnit)
    }

    /// Un aliment du catalogue en portions : `grams = portion.grams × quantity`. `nil` si l'aliment n'a pas d'`id`.
    public static func food(_ food: Food, portion: Portion, quantity: Double) -> MealItemDraft? {
        guard let id = food.id else { return nil }
        return .food(id: id, grams: portion.grams(quantity: quantity), quantity: quantity, quantityUnit: portion.label)
    }

    /// Une saisie libre : nom, grammes et valeurs de l'élément.
    public static func freeform(name: String, grams: Double, kcal: Double?, protein: Double? = nil, carbs: Double? = nil,
                                fat: Double? = nil) -> MealItemDraft {
        MealItemDraft(grams: grams, name: name, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    private init(foodItemId: FlexibleID? = nil, grams: Double, quantity: Double? = nil, quantityUnit: String? = nil,
                 name: String? = nil, kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
        self.foodItemId = foodItemId
        self.grams = grams
        self.quantity = quantity
        self.quantityUnit = quantityUnit
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

/// Corps de `PATCH /nutrition/meals/:id/items/:itemId` (quantité, aliment) : seuls les champs non nuls partent.
public struct MealItemPatch: Encodable, Equatable, Sendable {
    public var foodItemId: FlexibleID?
    public var grams: Double?
    public var quantity: Double?
    public var quantityUnit: String?
    public var name: String?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?

    public init(foodItemId: FlexibleID? = nil, grams: Double? = nil, quantity: Double? = nil, quantityUnit: String? = nil,
                name: String? = nil, kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
        self.foodItemId = foodItemId
        self.grams = grams
        self.quantity = quantity
        self.quantityUnit = quantityUnit
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

// MARK: - Analyse IA

/// Corps de `POST /nutrition/parse-meal` : un texte, ou une photo en data URL.
public struct ParseMealRequest: Encodable, Equatable, Sendable {
    public var text: String?
    public var image: String?

    public static func text(_ text: String) -> ParseMealRequest { ParseMealRequest(text: text, image: nil) }

    /// Une photo JPEG, envoyée en `data:image/jpeg;base64,…`.
    public static func photo(jpegData: Data) -> ParseMealRequest {
        ParseMealRequest(text: nil, image: "data:image/jpeg;base64,\(jpegData.base64EncodedString())")
    }
}

/// Un élément proposé par l'analyse IA.
public struct ParsedMealItem: Decodable, Equatable, Sendable {
    public var name: String
    public var grams: Double?
    public var quantity: Double?
    public var quantityUnit: String?
    public var foodItemId: FlexibleID?
    public var nutrition: NutritionValues

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        func first(_ names: String...) -> String? { names.lazy.compactMap { c.lenientString(LenientKey($0)) }.first }
        func number(_ names: String...) -> Double? { names.lazy.compactMap { c.lenientDouble(LenientKey($0)) }.first }
        name = first("name", "food", "label", "description") ?? ""
        grams = number("grams", "quantityG", "weightG", "weight")
        quantity = number("quantity", "qty")
        quantityUnit = first("quantityUnit", "unit")
        foodItemId = c.lenient(FlexibleID.self, LenientKey("foodItemId"))
        nutrition = (try? NutritionValues(from: decoder)) ?? NutritionValues()
    }

    /// L'élément à ajouter au repas : l'aliment du catalogue s'il est reconnu, sinon une saisie libre.
    /// `nil` sans poids (l'utilisateur doit le préciser).
    public var mealItemDraft: MealItemDraft? {
        guard let grams, grams > 0 else { return nil }
        if let foodItemId { return .food(id: foodItemId, grams: grams, quantity: quantity, quantityUnit: quantityUnit) }
        return .freeform(name: name, grams: grams, kcal: nutrition.kcal, protein: nutrition.protein,
                         carbs: nutrition.carbs, fat: nutrition.fat)
    }
}

/// Réponse de `POST /nutrition/parse-meal`. Hypothèse (forme non documentée) : une liste d'éléments
/// (`items`, `foods`… ou tout autre tableau), éventuellement sous `result`/`meal`/`data`, avec des
/// totaux (`totals`) et un nom/résumé facultatifs. Chaque élément : nom, grammes, kcal et macros.
public struct ParsedMeal: Decodable, Equatable, Sendable {
    public var items: [ParsedMealItem]
    public var totals: NutritionValues?
    public var summary: String?

    public var displayTotals: NutritionValues {
        totals ?? items.reduce(NutritionValues()) { $0 + $1.nutrition }
    }

    public init(from decoder: Decoder) throws {
        items = (try? LenientList<ParsedMealItem>(from: decoder).items) ?? []
        guard let c = try? decoder.container(keyedBy: LenientKey.self) else { return }
        for wrapper in ["result", "meal", "data", "parsed"] {
            if let nested = c.lenient(ParsedMeal.self, LenientKey(wrapper)), !nested.items.isEmpty {
                self = nested
                return
            }
        }
        totals = c.lenient(NutritionValues.self, LenientKey("totals")) ?? c.lenient(NutritionValues.self, LenientKey("total"))
        summary = ["summary", "name", "description", "notes"].lazy.compactMap { c.lenientString(LenientKey($0)) }.first
    }
}

public extension APIError {
    /// 503 `ai-not-configured` : le compte n'a pas de clé OpenAI (`PATCH /users/me/private`).
    var isAINotConfigured: Bool {
        guard let payload else { return false }
        return [payload.code, payload.error].contains("ai-not-configured")
    }
}

// MARK: - Import

/// Une ligne de journal alimentaire à importer (export MyFitnessPal…).
public struct NutritionImportItem: Encodable, Equatable, Sendable {
    public var date: DayKey
    public var name: String
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var grams: Double?
    public var mealSlotKey: String?

    public init(date: DayKey, name: String, kcal: Double?, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil,
                grams: Double? = nil, mealSlotKey: String? = nil) {
        self.date = date
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.grams = grams
        self.mealSlotKey = mealSlotKey
    }
}

/// Réponse de `POST /nutrition/import`. Hypothèse : des compteurs facultatifs.
public struct NutritionImportResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var imported: Int?
    public var skipped: Int?
    public var duplicate: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        ok = c.lenientBool(LenientKey("ok"))
        imported = ["imported", "count", "created"].lazy.compactMap { c.lenientInt(LenientKey($0)) }.first
        skipped = c.lenientInt(LenientKey("skipped"))
        duplicate = c.lenientBool(LenientKey("duplicate"))
    }
}

// MARK: - Objectifs secondaires (micronutriments)

/// Les objectifs secondaires des réglages (`GET /settings`) : les fibres sont une **cible** (l'atteindre est
/// réussi), les sucres, AG saturés et sodium des **plafonds** (les dépasser est raté). 0 ou absent = désactivé.
/// Décodé à part de `UserSettings` (domaine Réglages) : la réponse est la même, à plat ou sous `settings`.
public struct NutritionMicroGoals: Decodable, Equatable, Sendable {
    public var fiberGoal: Double?
    public var sugarLimit: Double?
    public var saturatedFatLimit: Double?
    public var sodiumLimitMg: Double?

    public init(fiberGoal: Double? = nil, sugarLimit: Double? = nil, saturatedFatLimit: Double? = nil, sodiumLimitMg: Double? = nil) {
        self.fiberGoal = fiberGoal
        self.sugarLimit = sugarLimit
        self.saturatedFatLimit = saturatedFatLimit
        self.sodiumLimitMg = sodiumLimitMg
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        if let nested = c.lenient(NutritionMicroGoals.self, LenientKey("settings")), !nested.isEmpty {
            self = nested
            return
        }
        fiberGoal = c.lenientDouble(LenientKey("fiberGoal"))
        sugarLimit = c.lenientDouble(LenientKey("sugarLimit"))
        saturatedFatLimit = c.lenientDouble(LenientKey("saturatedFatLimit"))
        sodiumLimitMg = c.lenientDouble(LenientKey("sodiumLimitMg"))
    }

    /// Aucun objectif secondaire réglé.
    public var isEmpty: Bool {
        [fiberGoal, sugarLimit, saturatedFatLimit, sodiumLimitMg].allSatisfy { ($0 ?? 0) <= 0 }
    }
}

// MARK: - Repas favoris (modèles de repas)

/// Un élément d'un repas favori (forme de l'app web : `buildMealItemPayloadFromItem`).
public struct MealTemplateItem: Codable, Equatable, Sendable {
    public var foodItemId: FlexibleID?
    public var name: String
    public var brand: String?
    public var grams: Double
    public var quantity: Double?
    public var quantityUnit: String?
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var saturatedFat: Double?
    public var fiber: Double?
    public var sugar: Double?
    public var sodiumMg: Double?

    public init(foodItemId: FlexibleID? = nil, name: String, brand: String? = nil, grams: Double, quantity: Double? = nil,
                quantityUnit: String? = nil, nutrition: NutritionValues = NutritionValues()) {
        self.foodItemId = foodItemId
        self.name = name
        self.brand = brand
        self.grams = grams
        self.quantity = quantity
        self.quantityUnit = quantityUnit
        kcal = nutrition.kcal
        protein = nutrition.protein
        carbs = nutrition.carbs
        fat = nutrition.fat
        saturatedFat = nutrition.saturatedFat
        fiber = nutrition.fiber
        sugar = nutrition.sugar
        sodiumMg = nutrition.sodiumMg
    }

    /// L'élément d'un repas enregistré, pour en faire un favori.
    public init(item: MealItem) {
        self.init(foodItemId: item.foodItemId, name: item.name ?? "", brand: item.brand, grams: item.grams ?? 0,
                  quantity: item.quantity, quantityUnit: item.quantityUnit, nutrition: item.nutrition)
    }

    private enum CodingKeys: String, CodingKey {
        case foodItemId, name, brand, grams, quantity, quantityUnit, kcal, protein, carbs, fat, saturatedFat, fiber, sugar, sodiumMg
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func d(_ key: CodingKeys) -> Double? { c.lenientDouble(key) }
        guard let grams = d(.grams) else {
            throw DecodingError.keyNotFound(CodingKeys.grams, .init(codingPath: c.codingPath, debugDescription: "grams manquant"))
        }
        self.grams = grams
        let rawID = c.lenient(FlexibleID.self, .foodItemId)
        foodItemId = rawID?.rawValue == "0" ? nil : rawID
        name = c.lenientString(.name) ?? ""
        brand = c.lenientString(.brand)
        quantity = d(.quantity)
        quantityUnit = c.lenientString(.quantityUnit)
        kcal = d(.kcal)
        protein = d(.protein)
        carbs = d(.carbs)
        fat = d(.fat)
        saturatedFat = d(.saturatedFat)
        fiber = d(.fiber)
        sugar = d(.sugar)
        sodiumMg = d(.sodiumMg)
    }

    public var nutrition: NutritionValues {
        NutritionValues(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar,
                        saturatedFat: saturatedFat, sodiumMg: sodiumMg)
    }
}

/// Un repas favori : un modèle d'ajout rapide de type `meal` dont le `payload` porte les éléments
/// (`{ version: 1, mealSlotKey, mealSlotLabel, items: […] }`, forme de l'app web). Les modèles sans élément
/// (simple ajout de kcal) ne sont pas des repas favoris.
public struct MealTemplate: Decodable, Equatable, Identifiable, Sendable {
    public var id: FlexibleID
    public var name: String
    public var isFavorite: Bool?
    public var mealSlotKey: String?
    public var items: [MealTemplateItem]

    public init(id: FlexibleID, name: String, isFavorite: Bool? = true, mealSlotKey: String? = nil, items: [MealTemplateItem]) {
        self.id = id
        self.name = name
        self.isFavorite = isFavorite
        self.mealSlotKey = mealSlotKey
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        guard let id = c.lenient(FlexibleID.self, LenientKey("id")) else {
            throw DecodingError.keyNotFound(LenientKey("id"), .init(codingPath: c.codingPath, debugDescription: "id manquant"))
        }
        if let type = c.lenientString(LenientKey("type")), type != "meal" {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "modèle \(type), pas un repas"))
        }
        let payload = try? c.nestedContainer(keyedBy: LenientKey.self, forKey: LenientKey("payload"))
        let items = payload?.lenient(LenientList<MealTemplateItem>.self, LenientKey("items"))?.items ?? []
        guard !items.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "repas favori sans élément"))
        }
        self.id = id
        self.items = items
        mealSlotKey = payload?.lenientString(LenientKey("mealSlotKey"))
        name = c.lenientString(LenientKey("name")) ?? payload?.lenientString(LenientKey("mealSlotLabel")) ?? ""
        isFavorite = c.lenientBool(LenientKey("isFavorite"))
    }

    /// Les totaux des éléments (affichage).
    public var totals: NutritionValues { items.reduce(NutritionValues()) { $0 + $1.nutrition } }
}

/// Corps de `POST /quick-entry/templates` pour un repas favori.
public struct MealTemplateDraft: Encodable, Equatable, Sendable {
    public struct Payload: Encodable, Equatable, Sendable {
        public var version = 1
        public var mealSlotKey: String
        public var mealSlotLabel: String
        public var mealType = "custom"
        public var items: [MealTemplateItem]
    }

    public var name: String
    public var type = "meal"
    public var isFavorite = true
    public var payload: Payload

    public init(name: String, mealSlotKey: String, mealSlotLabel: String, items: [MealTemplateItem]) {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        self.name = clean
        payload = Payload(mealSlotKey: mealSlotKey, mealSlotLabel: mealSlotLabel, items: items)
    }
}
