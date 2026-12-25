import XCTest
@testable import FadioFeatures

// Refonte de l'onglet Nutrition (lot 4) : journal par repas, macros par aliment, répartition, objectifs
// secondaires, idées pour finir la journée, semaine, Nutri-Score, boissons, jeûne, liste de courses.

private let day = DayKey("2026-12-16")!
/// 2026-12-16 12:00 UTC = 13:00 à Paris.
private let lunchTime = Date(timeIntervalSince1970: 1_797_422_400)

private func meals(_ json: String) throws -> [Meal] {
    try JSONCoding.decoder.decode(LenientList<Meal>.self, from: Data(json.utf8)).items
}

private func body(_ request: APIRequest) -> [String: Any] {
    guard let data = request.body, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private let todayJSON = #"""
{"meals":[
 {"id":"m1","entryDate":"2026-12-16","mealSlotKey":"breakfast","consumedAt":"2026-12-16T07:02:00.000Z","items":[
   {"id":"i1","foodItemId":88,"name":"Flocons d'avoine","grams":60,"kcal":225,"protein":8,"carbs":36,"fat":4,"fiber":6,"sugar":1,"sodiumMg":2},
   {"id":"i2","name":"Skyr","grams":150,"kcal":95,"protein":16,"carbs":6,"fat":0,"fiber":0,"sugar":5,"sodiumMg":60}],
  "totals":{"kcal":320,"protein":24,"carbs":42,"fat":4,"fiber":6,"sugar":6,"sodiumMg":62}},
 {"id":"m2","date":"2026-12-16","mealSlotKey":"lunch","items":[
   {"id":"i3","foodItemId":901,"name":"Bowl poulet riz","grams":420,"kcal":610,"protein":44,"carbs":58,"fat":22}]},
 {"id":"m3","date":"2026-12-16","mealSlotKey":"brunch","items":[{"id":"i4","name":"Pomme","grams":150,"kcal":80,"protein":0,"carbs":19,"fat":0}]},
 {"id":"old","date":"2026-12-15","mealSlotKey":"dinner","items":[{"id":"i9","name":"Pâtes","grams":300,"kcal":700,"protein":25,"carbs":110,"fat":15}]}
]}
"""#

final class NutritionRedesignTests: XCTestCase {
    // MARK: Modèles (décodage tolérant)

    func testMealItemDecodesMicronutrientsAndMealTime() throws {
        let list = try meals(todayJSON)
        let item = try XCTUnwrap(list.first?.items.first)
        XCTAssertEqual(item.fiber, 6)
        XCTAssertEqual(item.sodiumMg, 2)
        XCTAssertEqual(item.nutrition.fiber, 6)
        XCTAssertEqual(list.first?.consumedAt, "2026-12-16T07:02:00.000Z")
        XCTAssertEqual(list.first?.day, day, "entryDate est accepté")
    }

    func testMicroGoalsDecodeFlatOrNestedAndTemplatesSkipNonMeals() throws {
        let nested = try JSONCoding.decoder.decode(NutritionMicroGoals.self,
                                                   from: Data(#"{"settings":{"fiberGoal":30,"sodiumLimitMg":"2300"}}"#.utf8))
        XCTAssertEqual(nested.fiberGoal, 30)
        XCTAssertEqual(nested.sodiumLimitMg, 2300)
        let flat = try JSONCoding.decoder.decode(NutritionMicroGoals.self, from: Data(#"{"sugarLimit":50}"#.utf8))
        XCTAssertEqual(flat.sugarLimit, 50)
        XCTAssertTrue(NutritionMicroGoals().isEmpty)

        let json = #"""
        {"templates":[
          {"id":1,"name":"Café au lait","type":"meal","payload":{"kcalIn":90}},
          {"id":2,"name":"Eau","type":"hydration","payload":{"water":0.5}},
          {"id":3,"name":"Petit-déj habituel","type":"meal","isFavorite":true,
           "payload":{"version":1,"mealSlotKey":"breakfast","items":[{"foodItemId":88,"name":"Avoine","grams":60,"kcal":225,"protein":8},
                                                                  {"foodItemId":0,"name":"Banane","grams":110,"kcal":100}]}}]}
        """#
        let templates = try JSONCoding.decoder.decode(LenientList<MealTemplate>.self, from: Data(json.utf8)).items
        XCTAssertEqual(templates.map(\.name), ["Petit-déj habituel"])
        XCTAssertEqual(templates.first?.items.count, 2)
        XCTAssertNil(templates.first?.items.last?.foodItemId, "foodItemId 0 = saisie libre")
        XCTAssertEqual(templates.first?.totals.kcal, 325)
    }

    func testMealTemplateRequestsAndBody() throws {
        XCTAssertEqual(Endpoints.mealTemplates().path, "/quick-entry/templates")
        XCTAssertEqual(Endpoints.mealTemplates().query, ["type": "meal"])
        let draft = MealTemplateDraft(name: "  Mon déj  ", mealSlotKey: "lunch", mealSlotLabel: "Déjeuner",
                                      items: [MealTemplateItem(foodItemId: 901, name: "Bowl", grams: 420,
                                                               nutrition: NutritionValues(kcal: 610))])
        let request = try Endpoints.createMealTemplate(draft)
        XCTAssertEqual(request.method, .post)
        let json = body(request)
        XCTAssertEqual(json["name"] as? String, "Mon déj")
        XCTAssertEqual(json["type"] as? String, "meal")
        XCTAssertEqual(json["isFavorite"] as? Bool, true)
        let payload = try XCTUnwrap(json["payload"] as? [String: Any])
        XCTAssertEqual(payload["version"] as? Int, 1)
        XCTAssertEqual(payload["mealSlotKey"] as? String, "lunch")
        let items = try XCTUnwrap(payload["items"] as? [[String: Any]])
        XCTAssertEqual(items.first?["foodItemId"] as? Int, 901)
        XCTAssertNil(items.first?["fiber"], "les valeurs absentes ne partent pas")
        XCTAssertEqual(Endpoints.deleteMealTemplate(id: 3).path, "/quick-entry/templates/3")
    }

    // MARK: Journal par repas

    func testSectionsFollowUserSlotsKeepUnknownSlotsAndIgnoreOtherDays() throws {
        let sections = NutritionJournal.sections(meals: try meals(todayJSON), slotKeys: ["breakfast", "lunch", "dinner"], day: day)
        XCTAssertEqual(sections.map(\.slotKey), ["breakfast", "lunch", "dinner", "brunch"])
        XCTAssertEqual(sections[0].kcal, 320, "les totaux du serveur font foi")
        XCTAssertEqual(sections[1].kcal, 610, "sans totaux : somme des éléments")
        XCTAssertTrue(sections[2].isEmpty, "le dîner d'hier n'est pas compté")
        XCTAssertEqual(sections[0].items.map(\.id), ["m1/i1", "m1/i2"])
        XCTAssertEqual(sections[0].primaryMealID, "m1")
        XCTAssertEqual(NutritionJournal.total(of: sections).kcal, 1_010)
    }

    func testMacroEnergyShareUsesFourFourNine() {
        let share = MacroEnergyShare(NutritionValues(protein: 10, carbs: 10, fat: 10))
        XCTAssertEqual(share.protein, 40.0 / 170, accuracy: 0.0001)
        XCTAssertEqual(share.fat, 90.0 / 170, accuracy: 0.0001)
        XCTAssertEqual(share.protein + share.carbs + share.fat, 1, accuracy: 0.0001)
        XCTAssertTrue(MacroEnergyShare(NutritionValues()).isEmpty)
    }

    func testItemPreviewScalesEveryValueAndDayShare() {
        let scaled = NutritionJournal.scaled(NutritionValues(kcal: 100, protein: 10, fiber: 2, sodiumMg: 50), from: 100, to: 150)
        XCTAssertEqual(scaled.kcal, 150)
        XCTAssertEqual(scaled.protein, 15)
        XCTAssertEqual(scaled.fiber, 3)
        XCTAssertEqual(scaled.sodiumMg, 75)
        XCTAssertEqual(NutritionJournal.dayShare(26, goal: 130), 0.2)
        XCTAssertNil(NutritionJournal.dayShare(26, goal: 0))
    }

    func testMealClockReadsTheProfileTimeZone() {
        let clock = NutritionJournal.clock(of: "2026-12-16T07:02:00.000Z", timeZone: TimeZone(identifier: "Europe/Paris")!)
        XCTAssertEqual(clock?.hour, 8)
        XCTAssertEqual(clock?.minute, 2)
        XCTAssertNil(NutritionJournal.clock(of: "hier", timeZone: .current))
    }

    func testProteinSplitPerMealAndWhatIsLeftForTheNextEmptySlot() throws {
        let sections = NutritionJournal.sections(meals: try meals(todayJSON), slotKeys: ["breakfast", "lunch", "snack", "dinner"], day: day)
        let split = MacroSplit.build(sections: sections, macro: .protein, goal: 130)
        XCTAssertEqual(split.rows.map(\.grams), [24, 44, 0, 0, 0])
        XCTAssertEqual(split.eaten, 68)
        XCTAssertEqual(split.remaining, 62)
        XCTAssertEqual(split.rows[0].fraction, 24.0 / 130, accuracy: 0.0001)
        XCTAssertEqual(split.nextEmptySlotKey, nil, "le dernier moment noté (brunch) est en fin de liste")

        let ordered = NutritionJournal.sections(meals: try meals(todayJSON).filter { $0.mealSlotKey != "brunch" },
                                                slotKeys: ["breakfast", "lunch", "snack", "dinner"], day: day)
        XCTAssertEqual(MacroSplit.build(sections: ordered, macro: .protein, goal: 130).nextEmptySlotKey, "snack")
        XCTAssertNil(MacroSplit.build(sections: ordered, macro: .fat, goal: nil).remaining)
        XCTAssertTrue(MealProteinGoal.isReached(ordered[1]))
        XCTAssertFalse(MealProteinGoal.isReached(ordered[0]))
        XCTAssertFalse(MealProteinGoal.isReached(ordered[2]), "un repas vide n'atteint rien")
    }

    func testMicroRowsTargetVersusLimitAndSaltFromSodium() {
        let totals = NutritionValues(fiber: 31, sugar: 55, saturatedFat: 10, sodiumMg: 1_600)
        let rows = MicroGoalRow.build(totals: totals, goals: NutritionMicroGoals(fiberGoal: 30, sugarLimit: 50, sodiumLimitMg: 2_400))
        XCTAssertEqual(rows.map(\.nutrient), [.fiber, .sugar, .salt], "AG saturés sans plafond : pas de ligne")
        XCTAssertTrue(rows[0].reached)
        XCTAssertFalse(rows[0].exceeded)
        XCTAssertTrue(rows[1].exceeded)
        XCTAssertEqual(rows[1].fraction, 1)
        XCTAssertEqual(rows[2].grams, 4, accuracy: 0.0001)
        XCTAssertEqual(rows[2].goal ?? 0, 6, accuracy: 0.0001)
        XCTAssertFalse(rows[2].exceeded)

        let noGoals = MicroGoalRow.build(totals: NutritionValues(fiber: 12, sodiumMg: 800), goals: nil)
        XCTAssertEqual(noGoals.map(\.nutrient), [.fiber, .salt], "sans objectif : les valeurs connues, sans barre")
        XCTAssertNil(noGoals[0].goal)
        XCTAssertTrue(MicroGoalRow.build(totals: NutritionValues(), goals: nil).isEmpty)
    }

    // MARK: Copier, favoris, idées

    func testCopyKeepsCatalogFoodsAndFreeformValues() throws {
        let list = try meals(todayJSON)
        let ready = NutritionCopy.ready(list[0])
        XCTAssertEqual(ready.count, 2)
        XCTAssertEqual(ready[0].draft.foodItemId, 88)
        XCTAssertNil(ready[0].draft.kcal, "un aliment du catalogue est recalculé par le serveur")
        XCTAssertEqual(ready[1].draft.name, "Skyr")
        XCTAssertEqual(ready[1].draft.kcal, 95)
        XCTAssertEqual(ready[1].draft.sugar, 5)
        XCTAssertEqual(ready[1].draft.sodiumMg, 60)

        let sections = NutritionJournal.sections(meals: list, slotKeys: ["breakfast"], day: day)
        let template = try XCTUnwrap(NutritionCopy.template(from: sections[0], name: "Mon matin", slotLabel: "Petit-déjeuner"))
        XCTAssertEqual(template.payload.items.count, 2)
        XCTAssertNil(NutritionCopy.template(from: sections[0], name: "  ", slotLabel: "x"))
    }

    private func idea(_ id: String, kcal: Double, protein: Double) -> MealIdea {
        let draft = MealItemDraft.freeform(name: id, grams: 100, kcal: kcal, protein: protein)
        return MealIdea(id: id, name: id, origin: .favorite(id: id),
                        items: [ReadyItem(draft: draft, name: id, nutrition: NutritionValues(kcal: kcal, protein: protein))])
    }

    func testClosingSuggestionsFitWhatIsLeft() {
        let ideas = [idea("saumon", kcal: 620, protein: 42), idea("omelette", kcal: 540, protein: 34),
                     idea("skyr", kcal: 230, protein: 22), idea("pizza", kcal: 1_100, protein: 40),
                     idea("shake", kcal: 160, protein: 30)]
        let picked = DayClosing.suggest(remainingKcal: 650, remainingProtein: 48, ideas: ideas)
        XCTAssertEqual(picked.count, 3)
        XCTAssertEqual(picked[0].idea.id, "saumon")
        XCTAssertEqual(picked[0].fit, .matchesRemaining)
        XCTAssertEqual(picked[1].fit, .finishesProtein)
        XCTAssertEqual(picked[1].idea.id, "omelette")
        XCTAssertEqual(picked[2].fit, .light)
        XCTAssertEqual(picked[2].idea.id, "shake")
        XCTAssertFalse(picked.contains { $0.idea.id == "pizza" }, "trop gros pour ce qui reste")
        XCTAssertTrue(DayClosing.suggest(remainingKcal: 50, remainingProtein: 10, ideas: ideas).isEmpty, "journée bouclée")
        XCTAssertTrue(DayClosing.suggest(remainingKcal: nil, remainingProtein: nil, ideas: ideas).isEmpty)
    }

    func testCatchUpProposesTheUsualMealOfAForgottenDinner() throws {
        let json = #"""
        [{"id":"y1","date":"2026-12-15","mealSlotKey":"breakfast","items":[{"id":"a","name":"Avoine","grams":60,"kcal":225}]},
         {"id":"y2","date":"2026-12-15","mealSlotKey":"lunch","items":[{"id":"b","name":"Wrap","grams":250,"kcal":580}]},
         {"id":"d1","date":"2026-12-12","mealSlotKey":"dinner","items":[{"id":"c","name":"Pâtes bolognaise","grams":350,"kcal":710}]},
         {"id":"d2","date":"2026-12-10","mealSlotKey":"dinner","items":[{"id":"d","name":"Pâtes bolognaise","grams":350,"kcal":700}]},
         {"id":"d3","date":"2026-12-11","mealSlotKey":"dinner","items":[{"id":"e","name":"Soupe","grams":300,"kcal":200}]}]
        """#
        let yesterday = DayKey("2026-12-15")!
        let found = try XCTUnwrap(CatchUp.find(yesterday: yesterday, meals: try meals(json),
                                               slotKeys: ["breakfast", "lunch", "snack", "dinner"], dismissed: []))
        XCTAssertEqual(found.slotKey, "dinner")
        XCTAssertEqual(found.usual?.kcal, 710, "le plus fréquent, dans sa version la plus récente")
        XCTAssertNil(CatchUp.find(yesterday: yesterday, meals: try meals(json), slotKeys: ["breakfast", "lunch", "dinner"],
                                  dismissed: [CatchUp.key(day: yesterday, slotKey: "dinner")]))
        XCTAssertNil(CatchUp.find(yesterday: DayKey("2026-12-14")!, meals: try meals(json), slotKeys: [], dismissed: []),
                     "rien noté ce jour-là : pas de rattrapage")
    }

    func testWeekMacrosStatusesAndWeakestSlot() throws {
        let json = #"""
        [{"id":"1","date":"2026-12-14","mealSlotKey":"breakfast","items":[{"id":"a","name":"x","grams":1}],"totals":{"protein":12}},
         {"id":"2","date":"2026-12-14","mealSlotKey":"lunch","items":[{"id":"b","name":"x","grams":1}],"totals":{"protein":120}},
         {"id":"3","date":"2026-12-15","mealSlotKey":"breakfast","items":[{"id":"c","name":"x","grams":1}],"totals":{"protein":16}},
         {"id":"4","date":"2026-12-15","mealSlotKey":"dinner","items":[{"id":"d","name":"x","grams":1}],"totals":{"protein":40}},
         {"id":"5","date":"2026-12-16","mealSlotKey":"lunch","items":[{"id":"e","name":"x","grams":1}],"totals":{"protein":50}}]
        """#
        let days = (0..<7).map { day.adding(days: $0 - 6) }
        let week = WeekMacros.build(meals: try meals(json), days: days, today: day, proteinGoal: 130,
                                    slotKeys: ["breakfast", "lunch", "dinner"])
        XCTAssertEqual(week.days.map(\.status), [.noData, .noData, .noData, .noData, .reached, .missed, .inProgress])
        XCTAssertEqual(week.reachedCount, 1)
        XCTAssertEqual(week.countedDays, 2)
        XCTAssertEqual(week.averages.first { $0.slotKey == "breakfast" }?.average, 14)
        XCTAssertNil(week.averages.first { $0.slotKey == "lunch" && $0.days == 2 }, "aujourd'hui n'est pas compté")
        XCTAssertEqual(week.weakestSlotKey, "breakfast")
    }

    // MARK: Produits scannés

    func testNutriScoreEstimateAndSoftAlerts() {
        var granola = Food(id: 1, name: "Granola chocolat", kcalPer100g: 455, proteinPer100g: 9, carbsPer100g: 64, fatPer100g: 17)
        granola.sugarPer100g = 23
        granola.saturatedFatPer100g = 6
        granola.sodiumMgPer100g = 100
        granola.fiberPer100g = 6
        XCTAssertEqual(NutriScore.score(of: granola), 14, "17 points à limiter − 3 de fibres (protéines ignorées)")
        XCTAssertEqual(NutriScore.grade(of: granola), .d)
        XCTAssertEqual(FoodAlert.alerts(for: granola), [.sugar, .saturatedFat])

        var lentils = Food(name: "Lentilles", kcalPer100g: 116, proteinPer100g: 9)
        lentils.sugarPer100g = 1.8
        lentils.saturatedFatPer100g = 0.1
        lentils.sodiumMgPer100g = 2
        lentils.fiberPer100g = 8
        XCTAssertEqual(NutriScore.score(of: lentils), -7, "1 point d'énergie − 5 de fibres − 3 de protéines")
        XCTAssertEqual(NutriScore.grade(of: lentils), .a)

        // Le barème 2023 est plus strict sur le sucre et le sel : l'ancien donnait C.
        var cereals = Food(name: "Céréales", kcalPer100g: 380, proteinPer100g: 8)
        cereals.sugarPer100g = 25
        cereals.saturatedFatPer100g = 1.5
        cereals.sodiumMgPer100g = 300
        cereals.fiberPer100g = 5
        XCTAssertEqual(NutriScore.score(of: cereals), 13)
        XCTAssertEqual(NutriScore.grade(of: cereals), .d)

        var neutral = Food(name: "Neutre", kcalPer100g: 50)
        neutral.sugarPer100g = 1
        XCTAssertEqual(NutriScore.grade(of: neutral), .a, "0 point : A depuis 2023")
        var salty = Food(name: "Bouillon", kcalPer100g: 50)
        salty.sodiumMgPer100g = 2000
        XCTAssertEqual(NutriScore.score(of: salty), 20, "le sel compte jusqu'à 20 points")
        XCTAssertNil(NutriScore.grade(of: Food(name: "Inconnu", kcalPer100g: 100)), "sans nutriments à limiter : pas d'estimation")
        XCTAssertEqual(FoodAlert.salt.grams(in: NutritionValues(sodiumMg: 400)), 1, accuracy: 0.0001)
    }

    func testDrinksCountInWaterOrCalories() {
        XCTAssertEqual(QuickDrink.coffee.waterLiters, 0.15, accuracy: 0.0001)
        XCTAssertNil(QuickDrink.coffee.mealItem(name: "Café"))
        XCTAssertEqual(QuickDrink.beer.waterLiters, 0, "l'alcool ne compte pas dans l'eau")
        let beer = QuickDrink.beer.mealItem(name: "Bière")
        XCTAssertEqual(beer?.draft.kcal, 140)
        XCTAssertEqual(beer?.draft.grams, 330)
        XCTAssertEqual(QuickDrink.orangeJuice.waterLiters, 0)
        XCTAssertNotNil(QuickDrink.orangeJuice.mealItem(name: "Jus"))
    }

    // MARK: Sur cet iPhone

    @MainActor
    func testFastingLifecycleIsKeptOnTheDevice() async {
        let store = InMemoryNutritionStore()
        let memory = NutritionMemory(store: store)
        XCTAssertEqual(memory.fastingPlan, .sixteenEight)
        let start = Date(timeIntervalSince1970: 1_000_000)
        memory.startFast(at: start)
        let session = try? XCTUnwrap(memory.fasting)
        XCTAssertEqual(session?.targetEnd, start.addingTimeInterval(16 * 3_600))
        let later = start.addingTimeInterval(8 * 3_600 + 30 * 60)
        XCTAssertEqual(session?.progress(at: later) ?? 0, 8.5 / 16, accuracy: 0.0001)
        XCTAssertEqual(session?.elapsedParts(at: later).hours, 8)
        XCTAssertEqual(session?.elapsedParts(at: later).minutes, 30)
        XCTAssertFalse(session?.isGoalReached(at: later) ?? true)

        memory.setFastingPlan(.fourteenTen)
        memory.changeFastStart(to: start.addingTimeInterval(99_999), now: later)
        XCTAssertEqual(memory.fasting?.start, later, "jamais dans le futur")

        let reopened = NutritionMemory(store: store)
        XCTAssertEqual(reopened.fastingPlan, .fourteenTen)
        XCTAssertEqual(reopened.fasting?.plan, .fourteenTen)
        let ended = reopened.endFast(at: later.addingTimeInterval(3_600))
        XCTAssertNotNil(ended?.end)
        XCTAssertNil(reopened.fasting)
        XCTAssertEqual(NutritionMemory(store: store).fastingHistory.count, 1)
        XCTAssertNil(NutritionMemory(store: store).fasting)
    }

    // MARK: Jeûne et compte

    @MainActor
    private func fastingAccount(_ json: String, writer: RecordingWriter) -> (StubSender, FadioContext) {
        let sender = StubSender()
        sender.respond("GET /fasting", json: json)
        return (sender, FadioContext.stub(sender, writer: writer))
    }

    @MainActor
    func testFastingStaysOnTheDeviceUntilTheServerKnowsIt() async {
        let writer = RecordingWriter()
        let memory = NutritionMemory(store: InMemoryNutritionStore())
        memory.startFast(at: Date(timeIntervalSince1970: 1_000_000))
        // Serveur ancien (route inconnue), puis table absente.
        await memory.syncFasting(FadioContext.stub(StubSender(), writer: writer))
        let (_, context) = fastingAccount(#"{"configured":false,"sessions":[]}"#, writer: writer)
        await memory.syncFasting(context)
        XCTAssertTrue(writer.writes.isEmpty)
        XCTAssertFalse(memory.isFastingShared)
        XCTAssertNotNil(memory.fasting)
    }

    @MainActor
    func testFastsFromBeforeTheSyncAreSentOnceOldestFirst() async throws {
        // Le format d'avant : pas d'identifiant.
        let store = InMemoryNutritionStore()
        store.set(Data(#"{"value":[{"start":200000,"plan":"16:8","end":260000},{"start":100000,"plan":"14:10","end":150000}]}"#.utf8), for: "fastingHistory")
        store.set(Data(#"{"value":{"start":300000,"plan":"18:6"}}"#.utf8), for: "fasting")
        let memory = NutritionMemory(store: store)
        XCTAssertEqual(memory.fastingHistory.count, 2)
        let ids = memory.fastingHistory.compactMap(\.id)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(NutritionMemory(store: store).fastingHistory.compactMap(\.id), ids, "les identifiants restent")

        let writer = RecordingWriter()
        writer.keepsPending = true
        let (_, context) = fastingAccount(#"{"configured":true,"sessions":[]}"#, writer: writer)
        await memory.syncFasting(context)
        XCTAssertEqual(writer.writes.count, 3)
        let oldest = try XCTUnwrap(ids.last).uuidString.lowercased()
        XCTAssertEqual(writer.writes.first?.request.path, "/fasting/sessions/\(oldest)")
        XCTAssertTrue(memory.isFastingShared)
        // Rien de reçu encore par le serveur : son état vide n'efface rien, et rien ne repart.
        await memory.syncFasting(context)
        XCTAssertEqual(writer.writes.count, 3)
        XCTAssertNotNil(memory.fasting)
        XCTAssertEqual(memory.fastingHistory.count, 2)
    }

    @MainActor
    func testFastEndedElsewhereEndsHere() async throws {
        let memory = NutritionMemory(store: InMemoryNutritionStore())
        let start = Date(timeIntervalSince1970: 1_797_000_000.4567)
        memory.startFast(at: start)
        let id = try XCTUnwrap(memory.fasting?.id).uuidString.lowercased()
        let writer = RecordingWriter()
        let (sender, context) = fastingAccount(#"{"configured":true,"sessions":[]}"#, writer: writer)
        await memory.syncFasting(context)
        XCTAssertEqual(writer.writes.count, 1)

        var changes = 0
        memory.onFastingChange = { changes += 1 }
        let startText = WorkoutDates.string(start)
        sender.respond("GET /fasting", json: #"{"configured":true,"sessions":[{"id":"\#(id)","plan":"16:8","startedAt":"\#(startText)","endedAt":null}]}"#)
        await memory.syncFasting(context)
        XCTAssertEqual(changes, 0, "le même jeûne : l'écran verrouillé n'est pas relancé")
        XCTAssertEqual(memory.fasting?.start, start)

        let endText = WorkoutDates.string(start.addingTimeInterval(57_600))
        sender.respond("GET /fasting", json: #"{"configured":true,"sessions":[{"id":"\#(id)","plan":"16:8","startedAt":"\#(startText)","endedAt":"\#(endText)"}]}"#)
        await memory.syncFasting(context)
        XCTAssertNil(memory.fasting)
        XCTAssertEqual(memory.fastingHistory.count, 1)
        XCTAssertEqual(changes, 1)
    }

    func testMergeKeepsWhatTheServerDoesNotKnow() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        func fast(_ hours: Double, _ plan: FastingPlan = .sixteenEight, end: Double? = nil) -> FastingSession {
            FastingSession(start: t0.addingTimeInterval(hours * 3_600), plan: plan, end: end.map { t0.addingTimeInterval($0 * 3_600) }, id: UUID())
        }
        let old = fast(0, end: 16), mine = fast(24)
        let local = FastingState(current: mine, history: [old], plan: .sixteenEight)
        XCTAssertEqual(local.merged(with: [], limit: 30), local, "un serveur vide n'efface rien")
        // Un autre appareil a commencé puis terminé un jeûne plus récent : le mien a été remplacé.
        let newer = fast(48, .eighteenSix, end: 66)
        let replaced = local.merged(with: [newer], limit: 30)
        XCTAssertNil(replaced.current)
        XCTAssertEqual(replaced.history, [newer, old])
        XCTAssertEqual(replaced.plan, .eighteenSix)
        // Un plan choisi ici, sans jeûne en cours, n'est pas remis à l'ancien.
        let idle = FastingState(current: nil, history: [old], plan: .fourteenTen)
        XCTAssertEqual(idle.merged(with: [old], limit: 30), idle)
    }

    @MainActor
    func testShoppingListAndSettingsPersist() async throws {
        let store = InMemoryNutritionStore()
        let memory = NutritionMemory(store: store)
        memory.setPerMealProteinGoal(true)
        memory.addShopping(name: "  Œufs ")
        memory.addShopping(name: "œufs")
        XCTAssertEqual(memory.shopping.map(\.name), ["Œufs"], "pas de doublon (accents et casse ignorés)")
        let id = try XCTUnwrap(memory.shopping.first?.id)
        memory.toggleShopping(id)
        XCTAssertTrue(NutritionMemory(store: store).shopping.first?.isChecked ?? false)
        memory.clearCheckedShopping()
        XCTAssertTrue(memory.shopping.isEmpty)
        XCTAssertTrue(NutritionMemory(store: store).perMealProteinGoal)
        memory.dismissCatchUp(day: day, slotKey: "dinner")
        XCTAssertTrue(NutritionMemory(store: store).dismissedCatchUps.contains("2026-12-16|dinner"))
    }

    func testShoppingSuggestionsAddUpRecipesThenHabits() throws {
        let recipesJSON = #"""
        [{"id":"r1","name":"Chili","ingredients":[{"foodItemId":1,"name":"Haricots rouges","quantity":400},{"foodItemId":2,"name":"Bœuf","quantity":500}]},
         {"id":"r2","name":"Salade","ingredients":[{"foodItemId":1,"name":"haricots rouges","quantity":200}]}]
        """#
        let recipes = try JSONCoding.decoder.decode([Recipe].self, from: Data(recipesJSON.utf8))
        let frequent = try JSONCoding.decoder.decode([FoodHistoryItem].self, from: Data(
            #"[{"food":{"id":3,"name":"Skyr"},"count":9},{"food":{"id":2,"name":"bœuf"},"count":20},{"food":{"id":4,"name":"Pomme"},"count":12}]"#.utf8))
        let existing = [ShoppingItem(name: "Pomme", origin: .manual)]
        let items = ShoppingListBuilder.suggestions(recipes: recipes, frequent: frequent, existing: existing)
        XCTAssertEqual(items.map(\.name), ["Haricots rouges", "Bœuf", "Skyr"])
        XCTAssertEqual(items[0].grams, 600)
        XCTAssertEqual(items[0].origin, .recipe)
        XCTAssertEqual(items[2].origin, .habit)
    }

    // MARK: Modèle de l'onglet

    @MainActor
    func testHomeModelCopiesIntoTheSlotAndReusesTheMealCreatedOffline() async throws {
        let api = FakeAPI()
        api.on(.get, "/settings", .success(#"{"settings":{"fiberGoal":30}}"#))
        api.on(.get, "/nutrition/meals", .success(todayJSON))
        api.on(.get, "/nutrition/recipes", .success("[]"))
        api.on(.get, "/nutrition/foods/history", .success(#"[{"food":{"id":7,"name":"Riz","portions":[{"label":"bol","grams":180}]},"count":4}]"#))
        api.on(.get, "/quick-entry/templates", .success(#"{"templates":[]}"#))
        let writer = RecordingWriter()
        let model = NutritionHomeModel(context: makeContext(api: api, writer: writer, now: lunchTime))
        await model.load(day: day)
        XCTAssertEqual(model.microGoals?.fiberGoal, 30)
        XCTAssertEqual(model.history.value?.map(\.id.rawValue), ["old"], "seuls les jours avant le jour affiché")
        XCTAssertEqual(model.meals(on: day.adding(days: -1)).value?.count, 1)
        XCTAssertEqual(model.habits.first?.draft.grams, 180)
        XCTAssertEqual(model.habits.first?.draft.quantityUnit, "bol")

        let yesterday = try XCTUnwrap(model.history.value?.first)
        let ok = await model.copy(yesterday, to: "dinner", day: day, dayMeals: [])
        XCTAssertTrue(ok)
        let beer = try XCTUnwrap(QuickDrink.beer.mealItem(name: "Bière"))
        let ok2 = await model.add(beer.asArray, to: "dinner", day: day, dayMeals: [])
        XCTAssertTrue(ok2)
        let paths = writer.writes.map(\.request.path)
        XCTAssertEqual(paths.first, "/nutrition/meals")
        let local = try XCTUnwrap(writer.writes.first?.produces?.localID.rawValue)
        XCTAssertEqual(paths.dropFirst().filter { $0 == "/nutrition/meals/\(local)/items" }.count, 2, "un seul dîner créé")
        XCTAssertEqual(model.feedback, .added(name: "Bière", kcal: 140))
    }

    @MainActor
    func testHomeModelEditsMovesAndSavesFavorites() async throws {
        let writer = RecordingWriter()
        let model = NutritionHomeModel(context: makeContext(api: FakeAPI(), writer: writer, now: lunchTime))
        let list = try meals(todayJSON)
        let sections = NutritionJournal.sections(meals: list, slotKeys: ["breakfast", "lunch", "dinner"], day: day)
        let skyr = sections[0].items[1]

        let updated = await model.setGrams(200, for: skyr)
        XCTAssertTrue(updated)
        XCTAssertEqual(writer.writes.last?.request.path, "/nutrition/meals/m1/items/i2")
        XCTAssertEqual(body(try XCTUnwrap(writer.writes.last?.request))["grams"] as? Double, 200)

        let moved = await model.move(skyr, grams: 300, to: "lunch", day: day, dayMeals: list)
        XCTAssertTrue(moved)
        let moveWrites = writer.writes.suffix(2)
        XCTAssertEqual(moveWrites.first?.request.path, "/nutrition/meals/m2/items")
        XCTAssertEqual(body(try XCTUnwrap(moveWrites.first?.request))["kcal"] as? Double, 190)
        XCTAssertEqual(moveWrites.last?.request.method, .delete)
        XCTAssertEqual(model.feedback, .itemMoved(name: "Skyr"))

        let saved = await model.saveFavorite(sections[0], name: "Mon matin", slotLabel: "Petit-déjeuner")
        XCTAssertTrue(saved)
        XCTAssertEqual(writer.writes.last?.request.path, "/quick-entry/templates")
        XCTAssertEqual(model.favorites.value?.first?.name, "Mon matin")
        XCTAssertEqual(model.ideas.first?.name, "Mon matin")
    }

    // MARK: Démo (captures CI)

    @MainActor
    func testDemoFillsTheNutritionTab() async throws {
        let paris = TimeZone(identifier: "Europe/Paris")!
        let now = ISO8601DateFormatter().date(from: "2026-12-17T17:00:00Z")!
        let context = DemoServer.context(now: now, timeZone: paris)
        let today = TodayModel(context: context, memory: TodayMemory(store: InMemoryTodayStore()))
        await today.load()
        let home = NutritionHomeModel(context: context)
        await home.load(day: today.day)
        XCTAssertNil(home.favorites.error)
        XCTAssertNil(home.history.error)
        XCTAssertEqual(home.favorites.value?.count, 4)
        let sections = NutritionJournal.sections(meals: today.meals.value ?? [], slotKeys: today.mealSlotKeys, day: today.day)
        XCTAssertEqual(sections.map(\.slotKey), ["breakfast", "lunch", "snack", "dinner"])
        XCTAssertEqual(NutritionJournal.total(of: sections).kcal, 1_110)
        XCTAssertEqual(sections[0].items.count, 3)
        // Avec les objectifs secondaires de la démo : 4 lignes ; sans (réglages remplacés par un autre lot) : les valeurs connues.
        XCTAssertFalse(MicroGoalRow.build(totals: NutritionJournal.total(of: sections), goals: home.microGoals).isEmpty)
        let remaining = today.ring?.remaining
        let suggestions = DayClosing.suggest(remainingKcal: remaining, remainingProtein: 130 - 72, ideas: home.ideas)
        XCTAssertFalse(suggestions.isEmpty, "« Pour boucler ta journée » a des idées en démo")
        XCTAssertTrue(home.history.value?.isEmpty ?? false, "le serveur de démo ignore la date : rien avant aujourd'hui")
    }

    // MARK: Relecture de l'analyse IA

    func testReviewTotalsSumIncludedItemsOnly() {
        var editor = ParsedMealEditor(items: [
            EditableMealItem(name: "Riz", grams: 150, kcal: 195, protein: 4, carbs: 42, fat: 0.5),
            EditableMealItem(name: "Poulet", grams: 120, kcal: 198, protein: 37, carbs: nil, fat: 4.3),
            EditableMealItem(name: "Sauce", grams: 30, kcal: 120, protein: 1, carbs: 2, fat: 12, isIncluded: false),
        ])
        let totals = editor.estimatedTotals
        XCTAssertEqual(totals.kcal, 393)
        XCTAssertEqual(totals.protein, 41)
        XCTAssertEqual(totals.carbs, 42, "une macro absente d'un élément ne bloque pas la somme des autres")
        XCTAssertEqual(totals.fat ?? 0, 4.8, accuracy: 0.001)
        XCTAssertEqual(totals.kcal, editor.estimatedKcal)

        editor.items[2].isIncluded = true
        XCTAssertEqual(editor.estimatedTotals.fat ?? 0, 16.8, accuracy: 0.001)
    }

    func testReviewTotalsStayEmptyWithoutValues() {
        let editor = ParsedMealEditor(items: [
            EditableMealItem(name: "Pomme", grams: 150, kcal: nil, foodItemId: FlexibleID("12")),
        ])
        let totals = editor.estimatedTotals
        XCTAssertNil(totals.kcal)
        XCTAssertNil(totals.protein)
        XCTAssertFalse(editor.items[0].hasMacros)
        XCTAssertEqual(editor.items[0].nutrition, NutritionValues())
    }

    func testReviewItemValuesFollowGrams() {
        var item = EditableMealItem(name: "Pâtes", grams: 100, kcal: 150, protein: 5, carbs: 30, fat: 1)
        XCTAssertTrue(item.hasMacros)
        item.setGrams(200)
        XCTAssertEqual(item.nutrition, NutritionValues(kcal: 300, protein: 10, carbs: 60, fat: 2))
    }
}

private extension ReadyItem {
    var asArray: [ReadyItem] { [self] }
}
