import XCTest
@testable import FadioCore

final class NutritionAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private let skyrJSON = #"{"id":4012,"name":"Skyr nature","brand":"Maison","kcalPer100g":62,"proteinPer100g":11,"carbsPer100g":3.5,"fatPer100g":0.2,"portions":[{"label":"pot","grams":150}]}"#

    // MARK: Aliments

    func testFoodSearchFromDocumentation() throws {
        let result = try decode(FoodSearchResult.self, #"{"foods":[\#(skyrJSON)]}"#)
        let skyr = try XCTUnwrap(result.foods.first)
        XCTAssertEqual(skyr.id, 4012)
        XCTAssertEqual(skyr.name, "Skyr nature")
        XCTAssertEqual(skyr.brand, "Maison")
        XCTAssertEqual(skyr.kcalPer100g, 62)
        XCTAssertEqual(skyr.portions, [Portion(label: "pot", grams: 150)])

        let request = Endpoints.searchFoods("skyr", limit: 20)
        XCTAssertEqual(request.path, "/nutrition/foods/search")
        XCTAssertEqual(request.query, ["q": "skyr", "limit": "20"])
        XCTAssertEqual(Endpoints.searchFoods(barcode: "3017620422003").query, ["barcode": "3017620422003"])
    }

    func testExternalSearchFromDocumentation() throws {
        let result = try decode(FoodSearchResult.self, #"{"foods":[],"source":"openfoodfacts"}"#)
        XCTAssertTrue(result.foods.isEmpty)
        XCTAssertEqual(result.source, "openfoodfacts")
        let request = Endpoints.searchExternalFoods("nutella")
        XCTAssertEqual(request.path, "/nutrition/foods/external-search")
        XCTAssertEqual(request.query, ["q": "nutella"])

        let external = try decode(FoodSearchResult.self, #"{"foods":[{"name":"Pâte à tartiner","barcode":"3017620422003","kcalPer100g":"539","source":"openfoodfacts"},{"brand":"sans nom"}]}"#)
        XCTAssertEqual(external.foods.count, 1)
        XCTAssertNil(external.foods[0].id)
        XCTAssertEqual(external.foods[0].kcalPer100g, 539)
        XCTAssertEqual(external.foods[0].sourceValue, .openfoodfacts)
        XCTAssertEqual(external.foods[0].stableKey, "barcode:3017620422003")
    }

    func testFoodNutritionForGrams() throws {
        let skyr = try decode(Food.self, skyrJSON)
        let pot = skyr.nutrition(forGrams: 150)
        XCTAssertEqual(pot.kcal ?? 0, 93, accuracy: 0.0001)
        XCTAssertEqual(pot.protein ?? 0, 16.5, accuracy: 0.0001)
        XCTAssertEqual(pot.carbs ?? 0, 5.25, accuracy: 0.0001)
        XCTAssertEqual(pot.fat ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertNil(pot.fiber)
        XCTAssertEqual(skyr.nutrition(forGrams: 0).kcal, 0)
        XCTAssertEqual(skyr.nutrition(forGrams: -10).kcal, 0)
        XCTAssertEqual(skyr.nutrition(forGrams: .nan).kcal, 0)
        XCTAssertNil(Food(name: "Inconnu").nutrition(forGrams: 100).kcal)
    }

    func testPortionGrams() {
        let pot = Portion(label: "pot", grams: 150)
        XCTAssertEqual(pot.grams(quantity: 1), 150)
        XCTAssertEqual(pot.grams(quantity: 1.5), 225)
        XCTAssertEqual(pot.grams(quantity: 0), 0)
        XCTAssertEqual(pot.grams(quantity: -2), 0)
        XCTAssertEqual(pot.grams(quantity: .infinity), 0)
        XCTAssertEqual(Food(name: "Riz", servingSizeG: 80).suggestedPortions, [Portion(label: "portion", grams: 80)])
        XCTAssertEqual(Food(name: "Riz").suggestedPortions, [])
    }

    func testBarcodeLookup() throws {
        let request = Endpoints.foodByBarcode("3017620422003")
        XCTAssertEqual(request.path, "/nutrition/foods/barcode/3017620422003")
        XCTAssertEqual(request.query, ["external": "1"])
        XCTAssertEqual(Endpoints.foodByBarcode("123", external: false).query, [:])

        XCTAssertEqual(try decode(BarcodeLookupResult.self, #"{"food":\#(skyrJSON),"source":"catalog"}"#).food?.id, 4012)
        XCTAssertEqual(try decode(BarcodeLookupResult.self, skyrJSON).food?.name, "Skyr nature")
        XCTAssertFalse(try decode(BarcodeLookupResult.self, #"{"found":false}"#).found)
        XCTAssertFalse(try decode(BarcodeLookupResult.self, #"{"food":null}"#).found)
    }

    func testFoodHistory() throws {
        let request = Endpoints.foodHistory(sort: .frequent, mealSlotKey: "breakfast", limit: 10)
        XCTAssertEqual(request.path, "/nutrition/foods/history")
        XCTAssertEqual(request.query, ["sort": "frequent", "scope": "meal", "mealSlotKey": "breakfast", "limit": "10"])
        XCTAssertEqual(Endpoints.foodHistory().query, ["sort": "recent", "scope": "all"])

        let list = try decode(LenientList<FoodHistoryItem>.self, #"{"items":[{"food":\#(skyrJSON),"useCount":12,"lastUsedAt":"2026-12-16T08:00:00.000Z","grams":150},{"id":88,"name":"Flocons d'avoine","uses":"3"}]}"#)
        XCTAssertEqual(list.items.count, 2)
        XCTAssertEqual(list.items[0].food.id, 4012)
        XCTAssertEqual(list.items[0].count, 12)
        XCTAssertEqual(list.items[0].lastGrams, 150)
        XCTAssertEqual(list.items[1].food.name, "Flocons d'avoine")
        XCTAssertEqual(list.items[1].count, 3)
    }

    func testCreateFoodFromDocumentation() throws {
        let draft = FoodDraft(name: "Skyr nature", brand: "Maison", kcalPer100g: 62, proteinPer100g: 11, carbsPer100g: 3.5,
                              fatPer100g: 0.2, servingSizeG: 150, portions: [Portion(label: "pot", grams: 150)])
        let request = try Endpoints.createFood(draft)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/nutrition/foods")
        XCTAssertEqual(body(request), #"{"brand":"Maison","carbsPer100g":3.5,"fatPer100g":0.2,"kcalPer100g":62,"name":"Skyr nature","portions":[{"grams":150,"label":"pot"}],"proteinPer100g":11,"servingSizeG":150}"#)
    }

    func testCopyingAnExternalFood() throws {
        var food = try decode(Food.self, #"{"name":"Pâte","barcode":"301","kcalPer100g":539,"sugarPer100g":56,"source":"openfoodfacts"}"#)
        food.portions = (1...10).map { Portion(label: "p\($0)", grams: Double($0)) }
        let draft = FoodDraft(copying: food)
        XCTAssertEqual(draft.portions?.count, FoodDraft.maxPortions)
        XCTAssertEqual(draft.source, .openfoodfacts)
        XCTAssertEqual(draft.sugarPer100g, 56)
        XCTAssertNil(draft.forkedFromFoodId)
    }

    func testFoodReadAndUpdateRoutes() throws {
        XCTAssertEqual(Endpoints.food(id: 4012).path, "/nutrition/foods/4012")
        XCTAssertEqual(try decode(LenientObject<Food>.self, #"{"food":\#(skyrJSON)}"#).value.id, 4012)
        XCTAssertEqual(try decode(LenientObject<Food>.self, skyrJSON).value.id, 4012)

        let update = try Endpoints.updateFood(id: 4012, FoodPatch(kcalPer100g: 64))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/nutrition/foods/4012")
        XCTAssertEqual(body(update), #"{"kcalPer100g":64}"#)
        XCTAssertEqual(body(try Endpoints.updateFood(id: 9, FoodPatch(ingredients: [RecipeIngredientInput(foodItemId: 88, quantity: 80)]))), #"{"ingredients":[{"foodItemId":88,"quantity":80}]}"#)
    }

    // MARK: Recettes

    func testRecipesFromDocumentation() throws {
        let draft = RecipeDraft(name: "Porridge", servings: 2, ingredients: [RecipeIngredientInput(foodItemId: 4012, quantity: 150), RecipeIngredientInput(foodItemId: 88, quantity: 80)])
        let create = try Endpoints.createRecipe(draft)
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/nutrition/recipes")
        XCTAssertEqual(body(create), #"{"ingredients":[{"foodItemId":4012,"quantity":150},{"foodItemId":88,"quantity":80}],"name":"Porridge","servings":2}"#)

        let recipe = try decode(LenientObject<Recipe>.self, #"{"recipe":{"id":901,"name":"Porridge","servings":2,"kcalPer100g":140,"ingredients":[{"foodItemId":4012,"quantity":150,"food":\#(skyrJSON)},{"foodItemId":88,"quantity":80,"name":"Avoine"}]}}"#).value
        XCTAssertEqual(recipe.id, 901)
        XCTAssertEqual(recipe.ingredients.map(\.name), ["Skyr nature", "Avoine"])
        XCTAssertEqual(recipe.ingredients.first?.quantity, 150)

        XCTAssertEqual(Endpoints.recipes().path, "/nutrition/recipes")
        XCTAssertEqual(Endpoints.recipe(id: 901).path, "/nutrition/recipes/901")
        let update = try Endpoints.updateRecipe(id: 901, RecipePatch(servings: 3))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(body(update), #"{"servings":3}"#)
        XCTAssertEqual(Endpoints.deleteRecipe(id: 901).method, .delete)
        XCTAssertEqual(Endpoints.deleteRecipe(id: 901).path, "/nutrition/recipes/901")
        XCTAssertEqual(try decode(LenientList<Recipe>.self, #"{"recipes":[{"id":901,"name":"Porridge"},{"name":"sans id"}]}"#).items.count, 1)
    }

    // MARK: Repas

    func testMealEntryDate() throws {
        let meal = try decode(Meal.self, #"{"id":"m1","entryDate":"2026-12-17"}"#)
        XCTAssertEqual(meal.day?.rawValue, "2026-12-17")
    }

    func testMealsFromDocumentation() throws {
        let list = try decode(LenientList<Meal>.self, #"{"meals":[{"id":"uuid","date":"2026-12-16","mealSlotKey":"lunch","name":"Déjeuner","items":[{"id":"uuid","name":"Skyr nature","grams":150,"kcal":93,"protein":16.5,"carbs":5.3,"fat":0.3}]}]}"#)
        let meal = try XCTUnwrap(list.items.first)
        XCTAssertEqual(meal.id, "uuid")
        XCTAssertEqual(meal.day, DayKey("2026-12-16"))
        XCTAssertEqual(meal.mealSlotKey, "lunch")
        XCTAssertEqual(meal.items.first?.grams, 150)
        XCTAssertEqual(meal.items.first?.nutrition, NutritionValues(kcal: 93, protein: 16.5, carbs: 5.3, fat: 0.3))
        XCTAssertEqual(meal.totals.kcal, 93)

        let day = DayKey("2026-12-16")!
        XCTAssertEqual(Endpoints.meals(on: day).query, ["date": "2026-12-16"])
        XCTAssertEqual(Endpoints.meals(from: day, to: day, limit: 50).query, ["from": "2026-12-16", "to": "2026-12-16", "limit": "50"])
        XCTAssertEqual(Endpoints.meals(on: day).path, "/nutrition/meals")
    }

    func testMealTotalsPreferTheServer() throws {
        let meal = try decode(Meal.self, #"{"id":1,"items":[{"id":1,"kcal":100,"protein":10},{"id":2,"kcal":50}],"totals":{"kcal":151}}"#)
        XCTAssertEqual(meal.totals.kcal, 151)
        let summed = try decode(Meal.self, #"{"id":1,"items":[{"id":1,"kcal":100,"protein":10},{"id":2,"kcal":50}]}"#)
        XCTAssertEqual(summed.totals.kcal, 150)
        XCTAssertEqual(summed.totals.protein, 10)
        XCTAssertNil(summed.totals.fat)
    }

    func testCreateMealFromDocumentation() throws {
        let request = try Endpoints.createMeal(MealDraft(date: DayKey("2026-12-16")!, mealSlotKey: "lunch", name: "Déjeuner"))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/nutrition/meals")
        XCTAssertEqual(body(request), #"{"date":"2026-12-16","mealSlotKey":"lunch","name":"Déjeuner"}"#)
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(Endpoints.createdMealIDPointer, "/meal/id")

        // `{"meal":{}}` (extrait de la doc) n'a pas d'identifiant : la réponse complète en a un.
        XCTAssertThrowsError(try decode(LenientObject<Meal>.self, #"{"meal":{}}"#))
        XCTAssertEqual(try decode(LenientObject<Meal>.self, #"{"meal":{"id":"m1","items":[]}}"#).value.id, "m1")
    }

    func testMealReadUpdateDeleteRoutes() throws {
        XCTAssertEqual(Endpoints.meal(id: "m1").path, "/nutrition/meals/m1")
        let update = try Endpoints.updateMeal(id: "m1", MealPatch(mealSlotKey: "dinner", notes: "léger"))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/nutrition/meals/m1")
        XCTAssertEqual(body(update), #"{"mealSlotKey":"dinner","notes":"léger"}"#)
        XCTAssertEqual(Endpoints.deleteMeal(id: "m1").method, .delete)
        XCTAssertEqual(Endpoints.deleteMeal(id: "m1").path, "/nutrition/meals/m1")
    }

    func testAddMealItemFromDocumentation() throws {
        let request = try Endpoints.addMealItem(mealID: "m1", .food(id: 4012, grams: 150, quantity: 1, quantityUnit: "pot"))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/nutrition/meals/m1/items")
        XCTAssertEqual(body(request), #"{"foodItemId":4012,"grams":150,"quantity":1,"quantityUnit":"pot"}"#)

        let skyr = try decode(Food.self, skyrJSON)
        let fromPortion = try XCTUnwrap(MealItemDraft.food(skyr, portion: skyr.portions[0], quantity: 2))
        XCTAssertEqual(body(try Endpoints.addMealItem(mealID: "m1", fromPortion)), #"{"foodItemId":4012,"grams":300,"quantity":2,"quantityUnit":"pot"}"#)
        XCTAssertNil(MealItemDraft.food(Food(name: "sans id"), portion: Portion(label: "pot", grams: 1), quantity: 1))

        let freeform = try Endpoints.addMealItem(mealID: "m1", .freeform(name: "Tarte maison", grams: 120, kcal: 340, protein: 5, carbs: 40, fat: 18))
        XCTAssertEqual(body(freeform), #"{"carbs":40,"fat":18,"grams":120,"kcal":340,"name":"Tarte maison","protein":5}"#)
    }

    func testAddMealItemToAMealCreatedOffline() throws {
        let local = LocalID()
        let request = try Endpoints.addMealItem(mealID: local.rawValue, .food(id: 4012, grams: 150))
        XCTAssertEqual(request.path, "/nutrition/meals/\(local.rawValue)/items")
    }

    func testUpdateAndDeleteMealItem() throws {
        let update = try Endpoints.updateMealItem(mealID: "m1", itemID: "i1", MealItemPatch(grams: 200, quantity: 2, quantityUnit: "pot"))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/nutrition/meals/m1/items/i1")
        XCTAssertEqual(body(update), #"{"grams":200,"quantity":2,"quantityUnit":"pot"}"#)
        let delete = Endpoints.deleteMealItem(mealID: "m1", itemID: "i1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/nutrition/meals/m1/items/i1")
    }

    // MARK: IA et import

    func testParseMealRequestFromDocumentation() throws {
        let request = try Endpoints.parseMeal(.text("2 œufs, une tartine de pain complet et un café"))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/nutrition/parse-meal")
        XCTAssertEqual(body(request), #"{"text":"2 œufs, une tartine de pain complet et un café"}"#)

        let photo = try Endpoints.parseMeal(.photo(jpegData: Data([0xFF, 0xD8, 0xFF])))
        XCTAssertEqual(body(photo), #"{"image":"data:image\/jpeg;base64,\/9j\/"}"#)
    }

    func testParsedMealToleratesSeveralShapes() throws {
        let flat = try decode(ParsedMeal.self, #"{"items":[{"name":"Œuf","quantity":2,"unit":"pièce","grams":100,"kcal":143,"protein":12.6,"carbs":0.7,"fat":9.5},{"name":"Café","calories":2}],"totals":{"kcal":145},"summary":"Petit-déjeuner"}"#)
        XCTAssertEqual(flat.items.count, 2)
        XCTAssertEqual(flat.items[0].quantityUnit, "pièce")
        XCTAssertEqual(flat.items[1].nutrition.kcal, 2)
        XCTAssertEqual(flat.displayTotals.kcal, 145)
        XCTAssertEqual(flat.summary, "Petit-déjeuner")
        XCTAssertEqual(flat.items[0].mealItemDraft, .freeform(name: "Œuf", grams: 100, kcal: 143, protein: 12.6, carbs: 0.7, fat: 9.5))
        XCTAssertNil(flat.items[1].mealItemDraft)

        let wrapped = try decode(ParsedMeal.self, #"{"result":{"foods":[{"food":"Pain complet","grams":"40","foodItemId":77,"kcal":98}]}}"#)
        XCTAssertEqual(wrapped.items.first?.name, "Pain complet")
        XCTAssertEqual(wrapped.items.first?.mealItemDraft, .food(id: 77, grams: 40))
        XCTAssertEqual(wrapped.displayTotals.kcal, 98)

        let bare = try decode(ParsedMeal.self, #"[{"name":"Pomme","grams":150,"kcal":78}]"#)
        XCTAssertEqual(bare.items.count, 1)
        XCTAssertTrue(try decode(ParsedMeal.self, "{}").items.isEmpty)
    }

    func testAINotConfiguredError() {
        let error = APIError.from(response: json(503, #"{"error":"ai-not-configured","message":"Ajoutez votre clé OpenAI"}"#))
        XCTAssertTrue(error.isAINotConfigured)
        XCTAssertTrue(APIError.from(response: json(503, #"{"error":"unavailable","code":"ai-not-configured"}"#)).isAINotConfigured)
        XCTAssertFalse(APIError.from(response: json(503, #"{"error":"unavailable"}"#)).isAINotConfigured)
        XCTAssertFalse(APIError(kind: .transport).isAINotConfigured)
    }

    func testNutritionImportFromDocumentation() throws {
        let request = try Endpoints.importNutrition([NutritionImportItem(date: DayKey("2026-12-01")!, name: "Pomme", kcal: 80)])
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/nutrition/import")
        XCTAssertEqual(body(request), #"{"items":[{"date":"2026-12-01","kcal":80,"name":"Pomme"}]}"#)
        XCTAssertNotNil(request.idempotencyKey)
        let result = try decode(NutritionImportResult.self, #"{"ok":true,"imported":1,"skipped":0}"#)
        XCTAssertEqual(result.imported, 1)
        XCTAssertEqual(result.skipped, 0)
    }
}
