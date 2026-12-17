import XCTest
@testable import FadioFeatures

/// 2026-12-16 12:00 UTC = 13:00 à Paris (heure du déjeuner).
private let lunchTime = Date(timeIntervalSince1970: 1_797_422_400)
private let today = DayKey("2026-12-16")!

@MainActor
final class NutritionModelTests: XCTestCase {
    private func model(api: FakeAPI, writer: RecordingWriter = RecordingWriter(), slot: String? = nil,
                       day: DayKey = today) -> MealLogModel {
        MealLogModel(context: makeContext(api: api, writer: writer, now: lunchTime), day: day, slotKey: slot, query: nil)
    }

    private func stubBasics(_ api: FakeAPI, meals: String = "[]") {
        api.on(.get, "/settings", .success(#"{"settings":{"mealSlots":[{"key":"breakfast"},{"key":"lunch"},{"key":"dinner"}]}}"#))
        api.on(.get, "/nutrition/meals", .success(meals))
        api.on(.get, "/nutrition/foods/history", .success(#"[{"food":{"id":7,"name":"Riz"},"count":4,"lastGrams":180}]"#))
        api.on(.get, "/nutrition/recipes", .success(#"[{"id":"r1","name":"Chili","kcalPer100g":120}]"#))
    }

    func testSlotIsGuessedFromHourAndUserSlots() async {
        let api = FakeAPI()
        stubBasics(api)
        let log = model(api: api)
        await log.load()
        XCTAssertEqual(log.slotKey, "lunch")
        XCTAssertEqual(log.slots.map(\.key), ["breakfast", "lunch", "dinner"])
        XCTAssertEqual(log.recipes.value?.first?.name, "Chili")
        XCTAssertEqual(log.lastGrams(for: Food(id: 7, name: "Riz")), 180)
    }

    func testPastDayGuessesNoon() async {
        let api = FakeAPI()
        stubBasics(api)
        let log = model(api: api, day: DayKey("2026-12-10")!)
        await log.load()
        XCTAssertEqual(log.slotKey, "lunch")
    }

    func testTwoAddsReuseTheMealCreatedOffline() async throws {
        let api = FakeAPI()
        stubBasics(api)
        let writer = RecordingWriter()
        let log = model(api: api, writer: writer)
        await log.load()

        let riz = Food(id: 7, name: "Riz", kcalPer100g: 130)
        let ok_4968 = await log.add(riz, choice: PortionChoice(unit: .grams, quantity: 150))
        XCTAssertTrue(ok_4968)
        let ok_78916 = await log.addFreeform(name: "Sauce", grams: 30, kcal: 60)
        XCTAssertTrue(ok_78916)

        let paths = writer.writes.map(\.request.path)
        XCTAssertEqual(paths.count, 3)
        XCTAssertEqual(paths[0], "/nutrition/meals")
        let mealLocal = try XCTUnwrap(writer.writes[0].produces?.localID.rawValue)
        XCTAssertEqual(paths[1], "/nutrition/meals/\(mealLocal)/items")
        XCTAssertEqual(paths[2], "/nutrition/meals/\(mealLocal)/items")
        XCTAssertEqual(log.added.count, 2)
        XCTAssertEqual(log.added[0].estimatedKcal, 195)
        XCTAssertEqual(log.addedKcal, 255)
    }

    func testExistingMealOfTheSlotIsReused() async {
        let api = FakeAPI()
        stubBasics(api, meals: #"[{"id":41,"date":"2026-12-16","mealSlotKey":"lunch","items":[]}]"#)
        let writer = RecordingWriter()
        let log = model(api: api, writer: writer)
        await log.load()
        XCTAssertEqual(log.target, .existing(id: "41"))
        await log.add(Food(id: 7, name: "Riz"), choice: PortionChoice(unit: .grams, quantity: 100))
        XCTAssertEqual(writer.writes.map(\.request.path), ["/nutrition/meals/41/items"])

        await log.changeSlot("dinner")
        XCTAssertEqual(log.target, .new(MealDraft(date: today, mealSlotKey: "dinner")))
    }

    func testUndoDeletesTheItemByLocalID() async throws {
        let api = FakeAPI()
        stubBasics(api)
        let writer = RecordingWriter()
        let log = model(api: api, writer: writer)
        await log.load()
        await log.add(Food(id: 7, name: "Riz"), choice: PortionChoice(unit: .grams, quantity: 100))
        let added = try XCTUnwrap(log.added.first)
        await log.undo(added)
        XCTAssertTrue(log.added.isEmpty)
        let last = try XCTUnwrap(writer.writes.last)
        XCTAssertEqual(last.request.method, .delete)
        XCTAssertEqual(last.request.path, "/nutrition/meals/\(added.mealID)/items/\(added.id.rawValue)")
    }

    func testSearchMergesCatalogAndOpenFoodFactsWhenThin() async {
        let api = FakeAPI()
        stubBasics(api)
        api.on(.get, "/nutrition/foods/search", .success(#"{"foods":[{"id":1,"name":"Skyr nature"}]}"#))
        api.on(.get, "/nutrition/foods/external-search", .success(#"{"foods":[{"name":"Skyr vanille","barcode":"3017620422003"}],"source":"openfoodfacts"}"#))
        let log = model(api: api)
        await log.load()
        log.query = "skyr"
        await log.search()
        XCTAssertEqual(log.results.value?.map(\.name), ["Skyr nature", "Skyr vanille"])
        XCTAssertFalse(log.canSearchExternally)
    }

    func testSearchOfflineFails() async {
        let api = FakeAPI()
        stubBasics(api)
        api.on(.get, "/nutrition/foods/search", .failure(APIError(kind: .transport)))
        let log = model(api: api)
        await log.load()
        log.query = "riz"
        await log.search()
        XCTAssertEqual(log.results.error?.kind, .transport)
        XCTAssertEqual(log.matchingHistory.map(\.food.name), ["Riz"], "l'historique reste cherchable hors ligne")
    }

    func testAnalysisStates() async {
        let api = FakeAPI()
        stubBasics(api)
        let log = model(api: api)
        api.on(.post, "/nutrition/parse-meal", .failure(APIError(kind: .server, status: 503,
                                                                 payload: try! JSONCoding.decoder.decode(APIErrorPayload.self, from: Data(#"{"error":"ai-not-configured"}"#.utf8)))))
        await log.analyze(text: "un sandwich jambon beurre")
        XCTAssertEqual(log.analysis, .notConfigured)

        let offline = FakeAPI()
        stubBasics(offline)
        offline.on(.post, "/nutrition/parse-meal", .failure(APIError(kind: .transport)))
        let log2 = model(api: offline)
        await log2.analyze(text: "pâtes")
        XCTAssertEqual(log2.analysis, .offline)

        let ok = FakeAPI()
        stubBasics(ok)
        ok.on(.post, "/nutrition/parse-meal", .success(#"{"items":[{"name":"Pâtes","grams":200,"kcal":300}]}"#))
        let writer = RecordingWriter()
        let log3 = model(api: ok, writer: writer)
        await log3.load()
        await log3.analyze(text: "pâtes")
        guard case .review(let editor) = log3.analysis else { return XCTFail("relecture attendue") }
        let ok_94487 = await log3.save(editor)
        XCTAssertTrue(ok_94487)
        XCTAssertEqual(log3.analysis, .idle)
        XCTAssertEqual(writer.writes.count, 2)
        XCTAssertEqual(jsonBody(writer.writes[1].request)["name"] as? String, "Pâtes")

        let empty = FakeAPI()
        empty.on(.post, "/nutrition/parse-meal", .success(#"{"items":[]}"#))
        let log4 = model(api: empty)
        await log4.analyze(text: "???")
        XCTAssertEqual(log4.analysis, .nothingFound)
    }

    func testBarcodeOutcomes() async {
        let api = FakeAPI()
        api.on(.get, "/nutrition/foods/barcode/3017620422003", .success(#"{"food":{"name":"Pâte à tartiner","barcode":"3017620422003"},"source":"openfoodfacts"}"#))
        api.on(.get, "/nutrition/foods/barcode/96385074", .failure(APIError(kind: .notFound, status: 404)))
        api.on(.get, "/nutrition/foods/barcode/036000291452", .failure(APIError(kind: .transport)))
        let log = model(api: api)
        guard case .found(let found) = await log.lookup(barcode: "3017620422003") else { return XCTFail() }
        XCTAssertEqual(found.name, "Pâte à tartiner")
        let notFound = await log.lookup(barcode: "96385074")
        XCTAssertEqual(notFound, .notFound(barcode: "96385074"))
        let offline = await log.lookup(barcode: "036000291452")
        XCTAssertEqual(offline, .offline(barcode: "036000291452"))
    }

    // MARK: Modifier un repas

    func testMealEditIsOptimisticAndHidesTotalsUntilRecomputed() async throws {
        let api = FakeAPI()
        api.on(.get, "/settings", .success("{}"))
        api.on(.get, "/nutrition/meals/41", .success(#"{"meal":{"id":41,"mealSlotKey":"lunch","items":[{"id":1,"name":"Riz","grams":100,"kcal":130},{"id":2,"name":"Poulet","grams":120,"kcal":200}]}}"#))
        let writer = RecordingWriter()
        let edit = MealEditModel(context: makeContext(api: api, writer: writer, now: lunchTime), day: today, mealID: "41")
        await edit.load()
        XCTAssertEqual(edit.displayedTotals?.kcal, 330)
        let rice = try XCTUnwrap(edit.meal.value?.items.first)

        await edit.setGrams(200, for: rice)
        XCTAssertEqual(edit.meal.value?.items.first?.grams, 200)
        XCTAssertNil(edit.displayedTotals, "en attente du recalcul serveur")
        XCTAssertEqual(writer.writes.last?.request.path, "/nutrition/meals/41/items/1")
        XCTAssertEqual(jsonBody(writer.writes[0].request)["grams"] as? Double, 200)

        let chicken = try XCTUnwrap(edit.meal.value?.items.last)
        await edit.delete(chicken)
        XCTAssertEqual(edit.meal.value?.items.count, 1)
        XCTAssertEqual(writer.writes.last?.request.method, .delete)

        await edit.move(to: "dinner")
        XCTAssertEqual(edit.slotKey, "dinner")
        XCTAssertEqual(jsonBody(writer.writes.last!.request)["mealSlotKey"] as? String, "dinner")

        await edit.load()
        XCTAssertEqual(edit.displayedTotals?.kcal, 330, "rechargé : totaux du serveur")

        await edit.deleteMeal()
        XCTAssertTrue(edit.isDeleted)
        XCTAssertEqual(writer.writes.last?.request.path, "/nutrition/meals/41")
    }

    func testDeletingAnItemHidesTheServerTotals() async throws {
        let api = FakeAPI()
        api.on(.get, "/settings", .success("{}"))
        api.on(.get, "/nutrition/meals/41", .success(#"{"meal":{"id":41,"mealSlotKey":"lunch","items":[{"id":1,"name":"Riz","grams":100,"kcal":130},{"id":2,"name":"Poulet","grams":120,"kcal":200}]}}"#))
        let edit = MealEditModel(context: makeContext(api: api, writer: RecordingWriter(), now: lunchTime), day: today, mealID: "41")
        await edit.load()
        XCTAssertEqual(edit.displayedTotals?.kcal, 330)
        let chicken = try XCTUnwrap(edit.meal.value?.items.last)
        await edit.delete(chicken)
        XCTAssertNil(edit.displayedTotals, "les totaux du serveur comptent encore l'élément supprimé")
    }

    func testLocalMealIsPendingSync() async {
        let edit = MealEditModel(context: makeContext(api: FakeAPI()), day: today, mealID: LocalID().rawValue)
        XCTAssertTrue(edit.isPendingSync)
        await edit.load()
        XCTAssertNil(edit.meal.value)
    }

    // MARK: Recettes et aliments

    func testRecipeEditorCopiesExternalFoodsAndCreates() async throws {
        let editor = RecipeEditorModel(context: makeContext(api: FakeAPI()))
        XCTAssertFalse(editor.canSave)
        editor.name = " Chili "
        editor.add(Food(id: 5, name: "Haricots"), grams: 400)
        editor.add(Food(name: "Sauce tomate OFF", barcode: "3017620422003"), grams: 200)
        XCTAssertTrue(editor.canSave)
        XCTAssertEqual(editor.totalGrams, 600)

        let writes = try editor.plannedWrites(labels: .init(), recipeLabel: "Chili")
        XCTAssertEqual(writes.map(\.request.path), ["/nutrition/foods", "/nutrition/recipes"])
        let local = try XCTUnwrap(writes[0].produces?.localID.rawValue)
        let body = jsonBody(writes[1].request)
        XCTAssertEqual(body["name"] as? String, "Chili")
        let ingredients = try XCTUnwrap(body["ingredients"] as? [[String: Any]])
        XCTAssertEqual(ingredients[0]["foodItemId"] as? Int, 5)
        XCTAssertEqual(ingredients[1]["foodItemId"] as? String, local)
        XCTAssertEqual(ingredients[1]["quantity"] as? Double, 200)

        editor.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(editor.ingredients.first?.name, "Sauce tomate OFF")
    }

    func testRecipeEditorUpdatesExisting() async throws {
        let recipe = try JSONCoding.decoder.decode(Recipe.self, from: Data(#"{"id":"r1","name":"Chili","servings":4,"ingredients":[{"foodItemId":5,"quantity":400,"name":"Haricots"}]}"#.utf8))
        let editor = RecipeEditorModel(context: makeContext(api: FakeAPI()), recipe: recipe)
        XCTAssertEqual(editor.ingredients.count, 1)
        let writes = try editor.plannedWrites(labels: .init(), recipeLabel: "Chili")
        XCTAssertEqual(writes.map(\.request.method), [.patch])
        XCTAssertEqual(writes[0].request.path, "/nutrition/recipes/r1")
        XCTAssertNil(jsonBody(writes[0].request)["ingredients"], "ingrédients inchangés : non renvoyés")

        editor.ingredients[0].grams = 450
        let changed = try editor.plannedWrites(labels: .init(), recipeLabel: "Chili")
        XCTAssertEqual((jsonBody(changed[0].request)["ingredients"] as? [[String: Any]])?.first?["quantity"] as? Double, 450)
    }

    func testRecipeWithUnreadableIngredientsKeepsThem() async throws {
        let recipe = try JSONCoding.decoder.decode(Recipe.self, from: Data(#"{"id":"r1","name":"Chili","ingredients":[{"foodItemId":5,"quantity":400},{"name":"Épices maison","quantity":10}]}"#.utf8))
        let editor = RecipeEditorModel(context: makeContext(api: FakeAPI()), recipe: recipe)
        XCTAssertEqual(editor.hiddenIngredientCount, 1)
        XCTAssertTrue(editor.ingredientsAreLocked)

        editor.name = "Chili doux"
        XCTAssertTrue(editor.canSave, "renommer reste possible")
        let writes = try editor.plannedWrites(labels: .init(), recipeLabel: "Chili")
        XCTAssertNil(jsonBody(writes[0].request)["ingredients"], "la liste amputée n'est jamais renvoyée")
        XCTAssertEqual(jsonBody(writes[0].request)["name"] as? String, "Chili doux")

        editor.ingredients[0].grams = 300
        XCTAssertFalse(editor.canSave, "changer les ingrédients effacerait celui qu'on ne voit pas")
    }

    func testRecipesDeleteIsOptimistic() async throws {
        let api = FakeAPI()
        api.on(.get, "/nutrition/recipes", .success(#"{"recipes":[{"id":"r1","name":"Chili"},{"id":"r2","name":"Curry"}]}"#))
        let writer = RecordingWriter()
        let model = RecipesModel(context: makeContext(api: api, writer: writer))
        await model.load()
        let chili = try XCTUnwrap(model.recipes.value?.first)
        await model.delete(chili, label: "Chili")
        XCTAssertEqual(model.recipes.value?.map(\.name), ["Curry"])
        await model.load()
        XCTAssertEqual(model.recipes.value?.map(\.name), ["Curry"], "pas de retour avant la synchro")
    }

    func testFoodEditorValidationAndBarcode() async throws {
        let writer = RecordingWriter()
        let editor = FoodEditorModel(context: makeContext(api: FakeAPI(), writer: writer), barcode: "3017620422003")
        XCTAssertEqual(editor.problems, [.missingName, .missingKcal])
        editor.name = "Pâte à tartiner"
        editor.kcalPer100g = 950
        XCTAssertEqual(editor.problems, [.kcalTooHigh])
        editor.kcalPer100g = 539
        editor.fatPer100g = 60
        editor.carbsPer100g = 57
        XCTAssertEqual(editor.problems, [.macrosInvalid])
        editor.fatPer100g = 31
        editor.addPortion()
        editor.portions[0].label = "cuillère"
        editor.portions[0].grams = 15
        XCTAssertTrue(editor.canSave)

        let ok_41513 = await editor.save(label: "Pâte à tartiner")
        XCTAssertTrue(ok_41513)
        let write = try XCTUnwrap(writer.writes.first)
        XCTAssertEqual(write.request.path, "/nutrition/foods")
        XCTAssertEqual(jsonBody(write.request)["barcode"] as? String, "3017620422003")
        XCTAssertEqual(jsonBody(write.request)["source"] as? String, "manual")
        XCTAssertEqual(write.produces?.localID, editor.createdLocalID)
        XCTAssertEqual(editor.savedFood.id?.rawValue, editor.createdLocalID?.rawValue)
    }

    func testMyFoodsKeepsOnlyMine() async {
        let api = FakeAPI()
        api.on(.get, "/nutrition/foods/history", .success(#"[{"food":{"id":1,"name":"Mon granola","userId":"u1"}},{"food":{"id":2,"name":"Banane"}},{"food":{"id":1,"name":"Mon granola","userId":"u1"}}]"#))
        let model = MyFoodsModel(context: makeContext(api: api))
        await model.load()
        XCTAssertEqual(model.foods.value?.map(\.name), ["Mon granola"])
    }
}
