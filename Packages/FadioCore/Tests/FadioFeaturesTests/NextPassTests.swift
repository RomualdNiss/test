import XCTest
@testable import FadioFeatures

/// L'eau qui ne revient plus en arrière, les valeurs d'un aliment, la feuille d'ajout unique, les noms de repas.
final class NextPassTests: XCTestCase {
    private let day = DayKey("2026-12-17")!

    private func meals(_ json: String) throws -> [Meal] {
        try JSONDecoder().decode(LenientList<Meal>.self, from: Data(json.utf8)).items
    }

    private func food(_ json: String) throws -> Food {
        try JSONDecoder().decode(Food.self, from: Data(json.utf8))
    }

    // MARK: Eau

    func testLedgerIgnoresAnAnswerThatLeftBeforeTheGlass() {
        var ledger = WaterLedger()
        ledger.received(total: 0.5, day: day, sent: [])
        let glass = UUID(), write = UUID()
        ledger.put(glass, liters: 0.25, day: day)
        XCTAssertEqual(ledger.pendingByDay[day] ?? 0, 0.25, accuracy: 0.0001)
        ledger.queued(glass, as: write)
        // La lecture est partie avant le verre : le serveur dit encore 0,5, le verre reste compté.
        XCTAssertTrue(ledger.sent(queue: [write]).isEmpty)
        ledger.received(total: 0.5, day: day, sent: [])
        XCTAssertEqual(ledger.pendingByDay[day] ?? 0, 0.25, accuracy: 0.0001)
        // Le verre est parti : la lecture suivante le contient, il n'est pas compté deux fois.
        let sent = ledger.sent(queue: [])
        XCTAssertEqual(sent, [glass])
        ledger.received(total: 0.75, day: day, sent: sent)
        XCTAssertEqual(ledger.pendingByDay[day] ?? 0, 0, accuracy: 0.0001)
    }

    func testLedgerDoesNotCountTwiceAGlassSentDuringTheRead() {
        var ledger = WaterLedger()
        ledger.received(total: 1, day: day, sent: [])
        let glass = UUID()
        ledger.put(glass, liters: 0.25, day: day)
        ledger.queued(glass, as: UUID())
        ledger.received(total: 1.25, day: day, sent: [])
        XCTAssertEqual(ledger.pendingByDay[day] ?? 0, 0, accuracy: 0.0001)
    }

    func testLedgerKeepsDaysApart() {
        var ledger = WaterLedger()
        ledger.put(UUID(), liters: 0.25, day: day)
        ledger.received(total: 2, day: day.adding(days: -1), sent: [])
        XCTAssertEqual(ledger.pendingByDay[day] ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertNil(ledger.pendingByDay[day.adding(days: -1)])
    }

    @MainActor
    func testWaterTapsAddUpInOneUndoableAction() async {
        let writer = RecordingWriter()
        let context = FadioContext.stub(StubSender(), writer: writer)
        let today = TodayModel(context: context, memory: TodayMemory(store: InMemoryTodayStore()))
        let bar = FadioBarModel(today: today, router: AppRouter())
        bar.undoWindow = 60
        for total in [0.25, 0.5, 0.75] {
            bar.addWater(liters: 0.25)
            XCTAssertEqual(bar.pending?.intent, .water(liters: total))
            XCTAssertEqual(today.waterLiters, total, accuracy: 0.0001, "le total monte à chaque tap")
        }
        XCTAssertTrue(writer.writes.isEmpty)
        bar.undo()
        XCTAssertEqual(today.waterLiters, 0, accuracy: 0.0001)

        bar.addWater(liters: 0.25)
        bar.addWater(liters: 0.25)
        await bar.commitNow()
        XCTAssertEqual(writer.writes.count, 1, "un seul envoi pour les taps cumulés")
        XCTAssertEqual(today.waterLiters, 0.5, accuracy: 0.0001)
    }

    // MARK: Valeurs d'un aliment

    @MainActor
    func testFoodValuesConvertBetweenBases() async throws {
        let editor = FoodEditorModel(context: FadioContext.stub(StubSender(), writer: RecordingWriter()))
        XCTAssertFalse(editor.canUsePortion)
        editor.switchBasis(to: .portion)
        XCTAssertEqual(editor.basis, .per100, "sans portion, on reste pour 100 g")
        editor.name = "Skyr"
        editor.servingSizeG = 150
        editor.set(60, for: .kcal)
        editor.set(0.1, for: .salt)
        editor.switchBasis(to: .portion)
        XCTAssertEqual(editor.value(.kcal) ?? 0, 90, accuracy: 0.001)
        editor.set(120, for: .kcal)
        XCTAssertEqual(editor.kcalPer100g ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(editor.kcalPerPortion ?? 0, 120, accuracy: 0.001)
        editor.switchBasis(to: .per100)
        XCTAssertEqual(editor.value(.kcal) ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(editor.sodiumMgPer100g ?? 0, 40, accuracy: 0.1, "0,1 g de sel, soit 40 mg de sodium")
        let body = jsonBody(try XCTUnwrap(editor.request))
        XCTAssertEqual(body["kcalPer100g"] as? Double ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(body["sodiumMgPer100g"] as? Double ?? 0, 40, accuracy: 0.1)
    }

    @MainActor
    func testSharedFoodIsCopiedAndMineIsUpdated() async throws {
        let context = FadioContext.stub(StubSender(), writer: RecordingWriter())
        let shared = try food(#"{"id":12,"name":"Lait","barcode":"3017620422003","kcalPer100g":46,"createdBy":null}"#)
        let copy = FoodEditorModel(context: context, food: shared)
        XCTAssertNil(copy.foodID)
        let created = try XCTUnwrap(copy.request)
        XCTAssertEqual(created.path, "/nutrition/foods")
        XCTAssertEqual(jsonBody(created)["forkedFromFoodId"] as? Int, 12)
        XCTAssertNil(jsonBody(created)["barcode"], "le code-barres reste à la fiche commune")

        let mine = try food(#"{"id":13,"name":"Granola","kcalPer100g":450,"createdBy":"u1"}"#)
        let edit = FoodEditorModel(context: context, food: mine)
        XCTAssertEqual(edit.request?.path, "/nutrition/foods/13")

        // Une seconde correction de la copie la modifie, sans en créer une autre.
        let ok = await copy.save(label: "Lait")
        XCTAssertTrue(ok)
        XCTAssertNotNil(FoodEditorModel(context: context, food: copy.savedFood).foodID)
    }

    // MARK: Feuille d'ajout

    @MainActor
    func testReadyItemsAreListedAndCanBeUndone() async {
        let writer = RecordingWriter()
        let model = MealLogModel(context: FadioContext.stub(StubSender(), writer: writer), day: day, slotKey: "lunch", query: nil)
        let items = [
            ReadyItem(draft: .food(id: 1, grams: 150), name: "Riz", nutrition: NutritionValues(kcal: 195)),
            ReadyItem(draft: .food(id: 2, grams: 120), name: "Poulet", nutrition: NutritionValues(kcal: 198)),
        ]
        let ok = await model.add(items)
        XCTAssertTrue(ok)
        XCTAssertEqual(model.added.map(\.name), ["Riz", "Poulet"])
        XCTAssertEqual(model.addedKcal, 393, accuracy: 0.001)
        XCTAssertEqual(writer.writes.count, 3, "le repas, puis ses deux aliments")
        await model.undo(model.added[0])
        XCTAssertEqual(model.added.map(\.name), ["Poulet"])
        let none = await model.add([ReadyItem]())
        XCTAssertFalse(none)
    }

    func testUsualsAreThoseOfTheSlot() throws {
        let list = try meals("""
        [{"id":1,"date":"2026-12-14","mealSlotKey":"breakfast","items":[
            {"id":1,"foodItemId":7,"name":"Skyr","grams":150},{"id":2,"foodItemId":8,"name":"Granola","grams":40}]},
         {"id":2,"date":"2026-12-16","mealSlotKey":"breakfast","items":[{"id":3,"foodItemId":7,"name":"Skyr","grams":200}]},
         {"id":3,"date":"2026-12-16","mealSlotKey":"dinner","items":[{"id":4,"foodItemId":8,"name":"Granola","grams":40}]}]
        """)
        let usuals = NutritionJournal.usuals(in: list, slotKey: "breakfast")
        XCTAssertEqual(usuals.map(\.name), ["Skyr"])
        XCTAssertEqual(usuals.first?.draft.grams, 200, "la dernière dose")
    }

    // MARK: Noms

    func testTheServersDefaultMealNameIsNotAName() throws {
        let list = try meals(#"[{"id":1,"name":"Meal","items":[]},{"id":2,"name":"Brunch","items":[]}]"#)
        XCTAssertNil(list[0].name)
        XCTAssertEqual(list[1].name, "Brunch")
    }
}
