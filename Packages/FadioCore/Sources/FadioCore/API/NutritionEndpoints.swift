import Foundation

public extension Endpoints {
    /// Pointeur JSON de l'identifiant créé par `createMeal` (`{"meal":{"id":…}}`), pour la file hors ligne.
    static let createdMealIDPointer = "/meal/id"
    /// Pointeur JSON de l'identifiant créé par `addMealItem`. `{"meal":…, "itemId":…}`.
    static let createdMealItemIDPointer = "/itemId"

    // MARK: Aliments

    /// Recherche (catalogue commun + mes aliments). Réponse : `FoodSearchResult`.
    static func searchFoods(_ text: String, limit: Int? = nil) -> APIRequest {
        var query = ["q": text]
        query["limit"] = limit.map(String.init)
        return .get("/nutrition/foods/search", query: query)
    }

    /// Recherche exacte par code-barres dans le catalogue. Réponse : `FoodSearchResult`.
    static func searchFoods(barcode: String, limit: Int? = nil) -> APIRequest {
        var query = ["barcode": barcode]
        query["limit"] = limit.map(String.init)
        return .get("/nutrition/foods/search", query: query)
    }

    /// Recherche dans Open Food Facts (2 caractères au moins ; 20 par minute). Réponse : `FoodSearchResult`.
    static func searchExternalFoods(_ text: String) -> APIRequest {
        .get("/nutrition/foods/external-search", query: ["q": text])
    }

    /// Un aliment par code-barres (catalogue, puis Open Food Facts si `external`). Réponse : `BarcodeLookupResult`.
    static func foodByBarcode(_ barcode: String, external: Bool = true) -> APIRequest {
        .get("/nutrition/foods/barcode/\(LenientPath.component(barcode))", query: external ? ["external": "1"] : [:])
    }

    /// Mes aliments récents ou fréquents, pour tous les repas ou un moment donné. Réponse : `LenientList<FoodHistoryItem>`.
    static func foodHistory(sort: FoodHistorySort = .recent, mealSlotKey: String? = nil, limit: Int? = nil) -> APIRequest {
        var query = ["sort": sort.rawValue, "scope": mealSlotKey == nil ? "all" : "meal"]
        query["mealSlotKey"] = mealSlotKey
        query["limit"] = limit.map(String.init)
        return .get("/nutrition/foods/history", query: query)
    }

    /// Crée un aliment perso. Réponse : `LenientObject<Food>`.
    static func createFood(_ draft: FoodDraft) throws -> APIRequest {
        try .write(.post, "/nutrition/foods", json: draft)
    }

    /// Un aliment. Réponse : `LenientObject<Food>`.
    static func food(id: FlexibleID) -> APIRequest {
        .get("/nutrition/foods/\(LenientPath.component(id.rawValue))")
    }

    /// Modifie un de mes aliments (ou une recette, avec `ingredients`).
    static func updateFood(id: FlexibleID, _ patch: FoodPatch) throws -> APIRequest {
        try .write(.patch, "/nutrition/foods/\(LenientPath.component(id.rawValue))", json: patch)
    }

    // MARK: Recettes

    /// Mes recettes. Réponse : `LenientList<Recipe>`.
    static func recipes() -> APIRequest { .get("/nutrition/recipes") }

    static func createRecipe(_ draft: RecipeDraft) throws -> APIRequest {
        try .write(.post, "/nutrition/recipes", json: draft)
    }

    /// Une recette et ses ingrédients. Réponse : `LenientObject<Recipe>`.
    static func recipe(id: FlexibleID) -> APIRequest {
        .get("/nutrition/recipes/\(LenientPath.component(id.rawValue))")
    }

    static func updateRecipe(id: FlexibleID, _ patch: RecipePatch) throws -> APIRequest {
        try .write(.patch, "/nutrition/recipes/\(LenientPath.component(id.rawValue))", json: patch)
    }

    static func deleteRecipe(id: FlexibleID) -> APIRequest {
        .write(.delete, "/nutrition/recipes/\(LenientPath.component(id.rawValue))")
    }

    // MARK: Repas

    /// Mes repas d'un jour (avec leurs éléments). Réponse : `LenientList<Meal>`.
    static func meals(on day: DayKey) -> APIRequest {
        .get("/nutrition/meals", query: ["date": day.rawValue])
    }

    /// Mes repas sur une période (bornes incluses). Réponse : `LenientList<Meal>`.
    static func meals(from: DayKey? = nil, to: DayKey? = nil, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query["from"] = from?.rawValue
        query["to"] = to?.rawValue
        query["limit"] = limit.map(String.init)
        return .get("/nutrition/meals", query: query)
    }

    /// Crée un repas. L'identifiant créé est à `createdMealIDPointer`. Réponse : `LenientObject<Meal>`.
    static func createMeal(_ draft: MealDraft) throws -> APIRequest {
        try .write(.post, "/nutrition/meals", json: draft)
    }

    /// Un repas. Réponse : `LenientObject<Meal>`.
    static func meal(id: FlexibleID) -> APIRequest {
        .get("/nutrition/meals/\(LenientPath.component(id.rawValue))")
    }

    static func updateMeal(id: FlexibleID, _ patch: MealPatch) throws -> APIRequest {
        try .write(.patch, "/nutrition/meals/\(LenientPath.component(id.rawValue))", json: patch)
    }

    /// Supprime un repas et ses éléments.
    static func deleteMeal(id: FlexibleID) -> APIRequest {
        .write(.delete, "/nutrition/meals/\(LenientPath.component(id.rawValue))")
    }

    /// Ajoute un élément à un repas. `mealID` peut être un identifiant local de la file hors ligne.
    static func addMealItem(mealID: String, _ draft: MealItemDraft) throws -> APIRequest {
        try .write(.post, "/nutrition/meals/\(LenientPath.component(mealID))/items", json: draft)
    }

    static func updateMealItem(mealID: String, itemID: String, _ patch: MealItemPatch) throws -> APIRequest {
        try .write(.patch, "/nutrition/meals/\(LenientPath.component(mealID))/items/\(LenientPath.component(itemID))", json: patch)
    }

    static func deleteMealItem(mealID: String, itemID: String) -> APIRequest {
        .write(.delete, "/nutrition/meals/\(LenientPath.component(mealID))/items/\(LenientPath.component(itemID))")
    }

    // MARK: Repas favoris (modèles d'ajout rapide de type `meal`)

    /// Mes repas favoris. Réponse : `LenientList<MealTemplate>` (les modèles sans élément sont ignorés).
    static func mealTemplates() -> APIRequest {
        .get("/quick-entry/templates", query: ["type": "meal"])
    }

    /// Enregistre un repas en favori. Réponse : `{ ok, template }`.
    static func createMealTemplate(_ draft: MealTemplateDraft) throws -> APIRequest {
        try .write(.post, "/quick-entry/templates", json: draft)
    }

    /// Retire un repas favori.
    static func deleteMealTemplate(id: FlexibleID) -> APIRequest {
        .write(.delete, "/quick-entry/templates/\(LenientPath.component(id.rawValue))")
    }

    // MARK: IA et import

    /// Analyse IA d'un repas (texte ou photo). En ligne seulement ; 10 par minute ;
    /// 503 `ai-not-configured` sans clé OpenAI (`APIError.isAINotConfigured`). Réponse : `ParsedMeal`.
    static func parseMeal(_ request: ParseMealRequest) throws -> APIRequest {
        try .write(.post, "/nutrition/parse-meal", json: request)
    }

    /// Importe un journal alimentaire. Réponse : `NutritionImportResult`.
    static func importNutrition(_ items: [NutritionImportItem]) throws -> APIRequest {
        struct Body: Encodable { let items: [NutritionImportItem] }
        return try .write(.post, "/nutrition/import", json: Body(items: items))
    }
}
