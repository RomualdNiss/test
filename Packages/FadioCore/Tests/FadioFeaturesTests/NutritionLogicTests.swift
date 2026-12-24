import XCTest
@testable import FadioFeatures

private func food(_ name: String, id: FlexibleID? = nil, kcal: Double? = 100, barcode: String? = nil, brand: String? = nil,
                  portions: [Portion] = [], source: String? = nil) -> Food {
    Food(id: id, name: name, brand: brand, kcalPer100g: kcal, portions: portions, barcode: barcode, source: source)
}

func jsonBody(_ request: APIRequest) -> [String: Any] {
    guard let body = request.body, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
    return object
}

final class NutritionLogicTests: XCTestCase {
    // MARK: Moments de repas

    func testSlotGuessFollowsTheHour() {
        let slots = MealSlots.defaultKeys.map { MealSlot(key: $0) }
        XCTAssertEqual(MealSlots.guess(hour: 7, slots: slots), "breakfast")
        XCTAssertEqual(MealSlots.guess(hour: 12, slots: slots), "lunch")
        XCTAssertEqual(MealSlots.guess(hour: 16, slots: slots), "snack")
        XCTAssertEqual(MealSlots.guess(hour: 20, slots: slots), "dinner")
        XCTAssertEqual(MealSlots.guess(hour: 2, slots: slots), "snack")
    }

    func testSlotGuessUsesOnlyTheUsersSlots() {
        let custom = [MealSlot(key: "lunch"), MealSlot(key: "dinner"), MealSlot(key: "preworkout", label: "Avant séance")]
        XCTAssertEqual(MealSlots.guess(hour: 8, slots: custom), "lunch")
        XCTAssertEqual(MealSlots.guess(hour: 16, slots: custom), "lunch")
        XCTAssertEqual(MealSlots.guess(hour: 1, slots: custom), "dinner")
        XCTAssertEqual(MealSlots.resolve(requested: "preworkout", hour: 8, slots: custom), "preworkout")
        XCTAssertEqual(MealSlots.resolve(requested: "breakfast", hour: 20, slots: custom), "dinner")
        XCTAssertEqual(MealSlots.localizationKey(for: "lunch"), "nutrition.slot.lunch")
        XCTAssertNil(MealSlots.localizationKey(for: "preworkout"))
    }

    // MARK: Écritures chaînées

    func testNewMealIsCreatedThenItemsCiteItsLocalID() throws {
        let plan = try NutritionWrites.addItems(
            [.food(food("Riz", id: 12), grams: 150, quantity: 150, unit: nil),
             .draft(.freeform(name: "Sauce", grams: 30, kcal: 60), name: "Sauce")],
            to: .new(MealDraft(date: DayKey("2026-12-16")!, mealSlotKey: "lunch")))

        XCTAssertEqual(plan.writes.count, 3)
        let create = plan.writes[0]
        XCTAssertEqual(create.request.path, "/nutrition/meals")
        XCTAssertEqual(create.produces?.jsonPointer, "/meal/id")
        XCTAssertEqual(create.produces?.localID.rawValue, plan.mealID)
        XCTAssertEqual(jsonBody(create.request)["mealSlotKey"] as? String, "lunch")

        XCTAssertEqual(plan.writes[1].request.path, "/nutrition/meals/\(plan.mealID)/items")
        XCTAssertEqual(jsonBody(plan.writes[1].request)["foodItemId"] as? Int, 12)
        XCTAssertEqual(jsonBody(plan.writes[1].request)["grams"] as? Double, 150)
        XCTAssertEqual(plan.writes[2].request.path, "/nutrition/meals/\(plan.mealID)/items")
        XCTAssertEqual(jsonBody(plan.writes[2].request)["name"] as? String, "Sauce")
        XCTAssertEqual(plan.itemIDs.count, 2)
        XCTAssertEqual(plan.writes[2].produces?.localID, plan.itemIDs[1])
        XCTAssertEqual(plan.writes[2].produces?.jsonPointer, "/itemId")
    }

    func testExistingMealGetsItemsOnly() throws {
        let plan = try NutritionWrites.addItems([.food(food("Pomme", id: "f-1"), grams: 120, quantity: 1, unit: "pièce")],
                                                to: .existing(id: "88"))
        XCTAssertEqual(plan.writes.map(\.request.path), ["/nutrition/meals/88/items"])
        XCTAssertEqual(jsonBody(plan.writes[0].request)["quantityUnit"] as? String, "pièce")
        XCTAssertEqual(plan.mealID, "88")
    }

    func testFoodWithoutIDIsCopiedFirst() throws {
        let off = food("Yaourt", barcode: "3017620422003", source: "openfoodfacts")
        let plan = try NutritionWrites.addItems([.food(off, grams: 125, quantity: nil, unit: nil)], to: .existing(id: "5"))
        XCTAssertEqual(plan.writes.count, 2)
        XCTAssertEqual(plan.writes[0].request.path, "/nutrition/foods")
        XCTAssertEqual(jsonBody(plan.writes[0].request)["barcode"] as? String, "3017620422003")
        XCTAssertEqual(jsonBody(plan.writes[0].request)["source"] as? String, "openfoodfacts")
        let foodLocal = try XCTUnwrap(plan.writes[0].produces?.localID)
        XCTAssertEqual(plan.writes[0].produces?.jsonPointer, NutritionWrites.createdFoodIDPointer)
        XCTAssertEqual(jsonBody(plan.writes[1].request)["foodItemId"] as? String, foodLocal.rawValue)
    }

    // MARK: Portions

    func testPortionChoiceGramsAndSteps() {
        let bowl = Portion(label: "bol", grams: 250)
        var choice = PortionChoice(unit: .portion(bowl), quantity: 1)
        XCTAssertEqual(choice.grams, 250)
        choice.increment()
        XCTAssertEqual(choice.quantity, 1.5)
        XCTAssertEqual(choice.grams, 375)
        choice.decrement()
        choice.decrement()
        choice.decrement()
        XCTAssertEqual(choice.quantity, 0.5, "jamais à zéro")
        choice.switchUnit(to: .grams)
        XCTAssertEqual(choice.quantity, 125)
        choice.switchUnit(to: .portion(bowl))
        XCTAssertEqual(choice.quantity, 0.5)
        XCTAssertFalse(PortionChoice(unit: .grams, quantity: 0).isValid)
    }

    func testQuickAmountsFollowTheUnit() {
        var choice = PortionChoice(unit: .grams, quantity: 100)
        XCTAssertEqual(choice.quickAmounts, [50, 100, 150, 200])
        choice.unit = .portion(Portion(label: "pot", grams: 150))
        XCTAssertTrue(choice.quickAmounts.isEmpty, "en portions, − et + suffisent")
    }

    /// Le doigt gardé sur + : de plus en plus vite, sans jamais dépasser ce que l'on peut enregistrer.
    func testHoldingAStepSpeedsUpWithinTheLimits() {
        XCTAssertGreaterThan(HoldRamp.delay(after: 0), HoldRamp.delay(after: 5))
        XCTAssertEqual(HoldRamp.delay(after: 500), 0.08, accuracy: 0.0001)
        XCTAssertEqual([0, 8, 18].map { HoldRamp.multiplier(at: $0, limit: 5) }, [1, 2, 5])
        XCTAssertEqual(HoldRamp.multiplier(at: 100, limit: 1), 1)

        var grams = PortionChoice(unit: .grams, quantity: 500)
        grams.increment(times: 5)
        XCTAssertEqual(grams.quantity, 550)
        grams.decrement(times: 100)
        XCTAssertEqual(grams.quantity, 10)
        grams.increment(times: 5_000)
        XCTAssertTrue(grams.isValid)

        var pots = PortionChoice(unit: .portion(Portion(label: "pot", grams: 150)), quantity: 1)
        pots.increment(times: 1_000)
        XCTAssertEqual(pots.quantity, 66.5)
        XCTAssertTrue(pots.isValid)
    }

    func testInitialChoicePrefersLastGramsThenFirstPortion() {
        let withPortion = food("Pain", id: 1, portions: [Portion(label: "tranche", grams: 30)])
        XCTAssertEqual(PortionChoice.initial(for: withPortion, lastGrams: 60), PortionChoice(unit: .grams, quantity: 60))
        XCTAssertEqual(PortionChoice.initial(for: withPortion).grams, 30)
        XCTAssertEqual(PortionChoice.initial(for: food("Riz", id: 2)), PortionChoice(unit: .grams, quantity: 100))
        XCTAssertEqual(PortionChoice.units(for: withPortion).count, 2)
    }

    func testPreviewIsPer100gScaledAndDraftNeedsAnID() {
        let rice = food("Riz", id: 3, kcal: 130)
        let choice = PortionChoice(unit: .grams, quantity: 200)
        XCTAssertEqual(choice.preview(of: rice).kcal, 260)
        XCTAssertNotNil(choice.draft(for: rice))
        XCTAssertNil(choice.draft(for: food("Sans id")))
    }

    // MARK: Recherche

    func testRankingPutsBestMatchesAndUsedFoodsFirstAndDropsDuplicates() throws {
        let catalog = [food("Pain complet", id: 1), food("Riz au lait", id: 2), food("Riz basmati", id: 3, barcode: "123")]
        let external = [food("Riz basmati", barcode: "123"), food("Riz", barcode: "999"), food("Galette de riz", barcode: "777")]
        let historyJSON = #"[{"food":{"id":3,"name":"Riz basmati"},"count":9}]"#
        let history = try JSONCoding.decoder.decode([FoodHistoryItem].self, from: Data(historyJSON.utf8))

        let merged = FoodSearchRanking.merge(catalog: catalog, external: external, history: history, query: "riz")
        XCTAssertEqual(merged.map(\.name), ["Riz", "Riz basmati", "Riz au lait", "Galette de riz", "Pain complet"], "ce que le serveur a trouvé reste, en dernier")
        XCTAssertEqual(merged.filter { $0.barcode == "123" }.count, 1)
    }

    func testRankingIgnoresAccentsAndCase() {
        let merged = FoodSearchRanking.merge(catalog: [food("Crème fraîche", id: 1), food("Café", id: 2)], external: [],
                                             history: [], query: "CREME")
        XCTAssertEqual(merged.first?.name, "Crème fraîche")
        XCTAssertEqual(FoodSearchRanking.normalize("  Pâtes   Bolo "), "pates bolo")
    }

    func testExternalSearchOnlyWhenCatalogIsThin() {
        XCTAssertTrue(FoodSearchRanking.shouldSearchExternally(query: "skyr", catalogCount: 1))
        XCTAssertFalse(FoodSearchRanking.shouldSearchExternally(query: "sk", catalogCount: 0))
        XCTAssertFalse(FoodSearchRanking.shouldSearchExternally(query: "pomme", catalogCount: 12))
    }

    // MARK: Code-barres

    func testBarcodeChecksums() {
        XCTAssertEqual(Barcode.normalized("3017620422003"), "3017620422003")
        XCTAssertNil(Barcode.normalized("3017620422004"))
        XCTAssertEqual(Barcode.normalized("96385074"), "96385074")
        XCTAssertEqual(Barcode.normalized("036000291452"), "036000291452")
        XCTAssertNil(Barcode.normalized("12AB"))
        XCTAssertNil(Barcode.normalized("12345"))
    }

    func testScanFilterIgnoresRepeatsAndReadsWhileBusy() {
        var filter = BarcodeScanFilter(cooldown: 3)
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(filter.accept("3017620422003", at: t0), "3017620422003")
        XCTAssertNil(filter.accept("96385074", at: t0.addingTimeInterval(0.5)), "occupé")
        filter.finish(at: t0.addingTimeInterval(1))
        XCTAssertNil(filter.accept("3017620422003", at: t0.addingTimeInterval(2)), "même code trop tôt")
        XCTAssertEqual(filter.accept("96385074", at: t0.addingTimeInterval(2)), "96385074")
        filter.finish(at: t0.addingTimeInterval(2))
        XCTAssertEqual(filter.accept("3017620422003", at: t0.addingTimeInterval(10)), "3017620422003")
        XCTAssertNil(filter.accept("3017620422004", at: t0.addingTimeInterval(20)), "clé fausse")
        filter.reset()
        XCTAssertEqual(filter.accept("3017620422003", at: t0.addingTimeInterval(10.1)), "3017620422003")
    }

    // MARK: Photo

    func testPhotoTargetSizeAndPick() {
        let size = MealPhoto.targetSize(width: 4032, height: 3024)
        XCTAssertEqual(size.width, 1024)
        XCTAssertEqual(size.height, 768)
        let small = MealPhoto.targetSize(width: 800, height: 600)
        XCTAssertEqual(small.width, 800)
        let big = Data(count: MealPhoto.maxBytes + 1)
        let ok = Data(count: 10)
        XCTAssertEqual(MealPhoto.pick([big, ok]), ok)
        XCTAssertEqual(MealPhoto.pick([big]), big)
        XCTAssertEqual(MealPhoto.dataURL(jpeg: Data([1, 2, 3])), "data:image/jpeg;base64,AQID")
        XCTAssertEqual(ParseMealRequest.photo(jpegData: Data([1, 2, 3])).image, MealPhoto.dataURL(jpeg: Data([1, 2, 3])))
    }

    // MARK: Relecture IA

    func testParsedMealEditorConvertsAndValidates() throws {
        let json = #"{"items":[{"name":"Poulet","grams":150,"kcal":240,"protein":45},{"name":"Riz","kcal":200},{"name":"Brocoli","grams":100,"foodItemId":44,"kcal":35}]}"#
        let parsed = try JSONCoding.decoder.decode(ParsedMeal.self, from: Data(json.utf8))
        var editor = ParsedMealEditor(parsed: parsed)
        XCTAssertEqual(editor.items.count, 3)
        XCTAssertFalse(editor.canSave, "le riz n'a pas de poids")
        XCTAssertEqual(editor.incompleteItems.map(\.name), ["Riz"])

        editor.items[1].setGrams(180)
        XCTAssertEqual(editor.items[1].kcal, 200, "sans poids d'origine, pas de mise à l'échelle")
        XCTAssertTrue(editor.canSave)

        editor.items[0].setGrams(300)
        XCTAssertEqual(editor.items[0].kcal, 480, "saisie libre : suit le poids")
        XCTAssertEqual(editor.items[0].protein, 90)
        editor.items[2].setGrams(200)
        XCTAssertEqual(editor.items[2].kcal, 35, "aliment du catalogue : recalculé par le serveur")

        editor.items[2].isIncluded = false
        XCTAssertEqual(editor.sources.count, 2)
        XCTAssertEqual(editor.estimatedKcal, 680)

        let drafts = editor.includedItems.compactMap(\.draft)
        XCTAssertEqual(drafts.count, 2)
        XCTAssertEqual(drafts[0].name, "Poulet")
        XCTAssertNil(drafts[0].foodItemId)
    }

    func testCatalogItemDraftKeepsFoodID() {
        let item = EditableMealItem(name: "Brocoli", grams: 100, kcal: 35, foodItemId: 44)
        XCTAssertEqual(item.draft?.foodItemId, 44)
        XCTAssertNil(item.draft?.name)
        XCTAssertNil(EditableMealItem(name: "  ", grams: 100, kcal: 1).draft)
    }
}
