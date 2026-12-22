import XCTest
@testable import FadioFeatures

/// Les widgets Repas rapide, Jeûne, Poids et Semaine sport, et le repas dicté à Siri.
final class QuickSurfacesTests: XCTestCase {
    /// Mercredi 16 décembre 2026, 17 h 53 à Paris.
    private let now = Date(timeIntervalSince1970: 1_797_440_000)
    private let today = DayKey("2026-12-16")!

    private let history = #"""
    {"foods":[
      {"food":{"id":11,"name":"Skyr nature","kcalPer100g":63,"proteinPer100g":10},"useCount":4,"lastGrams":150},
      {"food":{"id":12,"name":"Banane","kcalPer100g":90,"portions":[{"label":"banane moyenne","grams":120}]},"useCount":9},
      {"food":{"id":11,"name":"Skyr nature","kcalPer100g":63},"useCount":2,"lastGrams":100},
      {"food":{"name":"Barre inconnue","kcalPer100g":400},"useCount":20},
      {"food":{"id":13,"name":"Pain complet","kcalPer100g":250,"portions":[{"label":"1 tranche","grams":40}]},"useCount":1}
    ]}
    """#

    private func directory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("surfaces-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func items() throws -> [FoodHistoryItem] {
        try JSONDecoder().decode(LenientList<FoodHistoryItem>.self, from: Data(history.utf8)).items
    }

    // MARK: Fichiers et semaines

    func testSurfaceFileSaysWhenItChanged() throws {
        let file = FastingWidgetSnapshot.file(in: directory())
        let value = FastingWidgetSnapshot(session: FastingSession(start: Date(timeIntervalSince1970: 1_797_440_000.123), plan: .eighteenSix))
        XCTAssertNil(file.load())
        XCTAssertTrue(try file.save(value))
        XCTAssertEqual(file.load(), value, "relu tel quel, fractions de seconde comprises")
        XCTAssertFalse(try file.save(value), "rien de neuf : inutile de redessiner le widget")
        file.clear()
        XCTAssertNil(file.load())
    }

    func testWeekStartsOnMonday() {
        XCTAssertEqual(today.weekStart.rawValue, "2026-12-14")
        XCTAssertEqual(DayKey("2026-12-14")!.weekStart.rawValue, "2026-12-14")
        XCTAssertEqual(DayKey("2026-12-20")!.weekStart.rawValue, "2026-12-14")
        XCTAssertEqual(DayKey("2027-01-01")!.weekStart.rawValue, "2026-12-28")
        XCTAssertEqual(DayKey("1969-12-31")!.weekStart.rawValue, "1969-12-29")
    }

    // MARK: Repas rapide

    func testQuickFoodsAreTheMostEatenOnes() throws {
        let foods = QuickFoodsSnapshot.foods(from: try items())
        XCTAssertEqual(foods.map(\.name), ["Banane", "Skyr nature", "Pain complet"], "sans doublon ni aliment hors catalogue")
        XCTAssertEqual(foods[0].grams, 120)
        XCTAssertEqual(foods[0].unit, "banane moyenne")
        XCTAssertEqual(foods[0].kcal ?? 0, 108, accuracy: 0.001)
        XCTAssertEqual(foods[1].grams, 150, "la dernière quantité mangée")
    }

    func testAddedMessageFades() {
        let snapshot = QuickFoodsSnapshot(lastAdded: .init(name: "Skyr", at: now))
        XCTAssertEqual(snapshot.added(at: now)?.name, "Skyr")
        XCTAssertNotNil(snapshot.added(at: now.addingTimeInterval(299)))
        XCTAssertNil(snapshot.added(at: now.addingTimeInterval(300)))
        XCTAssertNil(snapshot.added(at: now.addingTimeInterval(-1)))
    }

    func testFoodInboxKeepsEveryTap() throws {
        let inbox = FoodInbox(directory: directory())
        let food = QuickFood(foodID: 12, name: "Banane", grams: 120)
        let first = FoodInbox.Entry(food: food, at: now), second = FoodInbox.Entry(food: food, at: now)
        try inbox.add(first)
        try inbox.add(second)
        XCTAssertEqual(inbox.entries(), [first, second])
        try inbox.remove(first.id)
        XCTAssertEqual(inbox.entries(), [second])
    }

    @MainActor
    func testQuickMealReusesTheMealOfTheMoment() async throws {
        let api = FakeAPI(), writer = RecordingWriter()
        api.on(.get, "/nutrition/meals", .success(#"{"meals":[{"id":7,"date":"2026-12-16","mealSlotKey":"lunch"},{"id":8,"date":"2026-12-16","mealSlotKey":"snack"}]}"#))
        let context = makeContext(api: api, writer: writer)
        let slot = try await QuickMealWriter().add([QuickFood(foodID: 12, name: "Banane", grams: 120).source], at: now, context: context)
        XCTAssertEqual(slot, "snack")
        XCTAssertEqual(writer.writes.map(\.request.path), ["/nutrition/meals/8/items"])
    }

    @MainActor
    func testTwoQuickMealsOfflineShareOneNewMeal() async throws {
        let writer = RecordingWriter()
        // Aucune réponse : comme hors ligne, sans cache.
        let context = makeContext(api: FakeAPI(), writer: writer)
        let food = QuickFood(foodID: 12, name: "Banane", grams: 120).source
        let quick = QuickMealWriter()
        try await quick.add([food], at: now, context: context)
        try await quick.add([food], at: now, context: context)
        let paths = writer.writes.map(\.request.path)
        XCTAssertEqual(paths.count, 3)
        XCTAssertEqual(paths.first, "/nutrition/meals")
        XCTAssertEqual(paths[1], paths[2], "les deux aliments vont dans le même repas")
        quick.forgetCreatedMeals()
        try await quick.add([food], at: now, context: context)
        XCTAssertEqual(writer.writes.count, 5)
    }

    // MARK: Repas dicté

    func testSpokenFoods() {
        let foods = SpokenFood.parse("150 g de skyr et une banane avec deux tranches de pain, 1,5 kilo de pommes")
        XCTAssertEqual(foods.map(\.words), [["skyr"], ["banane"], ["pain"], ["pommes"]])
        XCTAssertEqual(foods.map(\.grams), [150, nil, nil, 1_500])
        XCTAssertEqual(foods.map(\.count), [nil, 1, 2, nil])
        XCTAssertEqual(foods[2].portion, "tranche")
        XCTAssertEqual(SpokenFood.parse("J'ai mangé une pomme").first, SpokenFood(count: 1, words: ["pomme"]))
        XCTAssertEqual(SpokenFood.parse("Skyr 150 g").first, SpokenFood(grams: 150, words: ["skyr"]))
        XCTAssertEqual(SpokenFood.parse("1 l de lait").first?.grams, 1_000)
        XCTAssertEqual(SpokenFood.parse("20 cl de lait").first?.grams, 200)
        XCTAssertEqual(SpokenFood.parse("un œuf").first?.words, ["oeuf"])
        XCTAssertEqual(SpokenFood.parse("  et  "), [])
    }

    func testSpokenFoodPicksTheClosestName() {
        let foods = [Food(id: 1, name: "Riz au lait"), Food(id: 2, name: "Riz"), Food(id: 3, name: "Œufs brouillés")]
        XCTAssertEqual(SpokenFood(words: ["riz"]).best(in: foods)?.id, 2)
        XCTAssertEqual(SpokenFood(words: ["oeuf"]).best(in: foods)?.id, 3)
        XCTAssertNil(SpokenFood(words: ["poulet"]).best(in: foods))
        XCTAssertNil(SpokenFood(count: 2, portion: "bol", words: ["riz"]).amount(of: foods[1], lastGrams: 180), "un bol de riz : poids inconnu, on n'invente pas")
    }

    func testSpokenMealFromHabits() async throws {
        let api = FakeAPI()
        api.on(.get, "/nutrition/foods/history", .success(history))
        let meal = try await SpokenMealReader.read("du skyr, une banane et deux tranches de pain", context: makeContext(api: api))
        XCTAssertEqual(meal.lines, [.init(name: "Skyr nature", grams: 150), .init(name: "Banane", grams: 120), .init(name: "Pain complet", grams: 80)])
        XCTAssertEqual(meal.kcal ?? 0, 94.5 + 108 + 200, accuracy: 0.001)
        XCTAssertEqual(meal.sources.count, 3)
        XCTAssertFalse(api.requests.contains { $0.method == .post }, "pas d'analyse quand tout est déjà connu")
    }

    func testSpokenMealUsesTheServerThenTheCatalogue() async throws {
        let api = FakeAPI()
        api.on(.get, "/nutrition/foods/history", .success(history))
        api.on(.post, "/nutrition/parse-meal", .success(#"{"items":[{"name":"Lasagnes","grams":300,"kcal":420}]}"#))
        let parsed = try await SpokenMealReader.read("une part de lasagnes", context: makeContext(api: api))
        XCTAssertEqual(parsed.lines, [.init(name: "Lasagnes", grams: 300)])
        XCTAssertEqual(parsed.kcal, 420)

        let catalogue = FakeAPI()
        catalogue.on(.get, "/nutrition/foods/search", .success(#"{"foods":[{"id":30,"name":"Lentilles","kcalPer100g":116}]}"#))
        let found = try await SpokenMealReader.read("200 g de lentilles", context: makeContext(api: catalogue))
        XCTAssertEqual(found.lines, [.init(name: "Lentilles", grams: 200)])
        XCTAssertEqual(found.kcal ?? 0, 232, accuracy: 0.001)
    }

    func testSpokenMealNamesWhatItMissed() async {
        let api = FakeAPI()
        api.on(.get, "/nutrition/foods/history", .success(history))
        do {
            _ = try await SpokenMealReader.read("une banane et du tofu fumé", context: makeContext(api: api))
            XCTFail("rien ne doit être ajouté à moitié")
        } catch {
            XCTAssertEqual(error as? SpokenMealError, .notUnderstood(["tofu fume"]))
        }
    }

    // MARK: Jeûne

    func testFastingActivitiesCoverTheEnd() {
        let session = FastingSession(start: now, plan: .sixteenEight)
        XCTAssertTrue(FastingActivityPlan.shouldStart(session, now: now))
        XCTAssertEqual(FastingActivityPlan.finalStart(session, now: now), now.addingTimeInterval(13 * 3_600))
        let late = now.addingTimeInterval(7 * 3_600)
        XCTAssertEqual(FastingActivityPlan.finalStart(session, now: late), late.addingTimeInterval(8 * 3_600), "jamais deux à la fois")
        XCTAssertNil(FastingActivityPlan.finalStart(session, now: now.addingTimeInterval(8 * 3_600)), "la première va jusqu'au bout")
        XCTAssertFalse(FastingActivityPlan.shouldStart(session, now: now.addingTimeInterval(16 * 3_600)))
    }

    @MainActor
    func testFastingChangesAreAnnounced() async {
        let memory = NutritionMemory(store: InMemoryNutritionStore())
        var changes = 0
        memory.onFastingChange = { changes += 1 }
        memory.startFast(at: now)
        XCTAssertEqual(changes, 1)
        memory.changeFastStart(to: now.addingTimeInterval(-3_600), now: now)
        XCTAssertEqual(changes, 2)
        memory.setFastingPlan(.eighteenSix)
        XCTAssertEqual(changes, 3)
        XCTAssertEqual(memory.fasting?.plan, .eighteenSix)
        memory.endFast(at: now)
        XCTAssertEqual(changes, 4)
    }

    // MARK: Poids

    func testWeightSnapshot() {
        let snapshot = WeightWidgetSnapshot(points: [WeightPoint(day: today.adding(days: -40), kg: 90), WeightPoint(day: today.adding(days: -20), kg: 80),
                                                     WeightPoint(day: today.adding(days: -10), kg: 79)], targetKg: 75, timeZoneID: "Europe/Paris")
        XCTAssertEqual(snapshot.visible(at: now).map(\.kg), [80, 79], "30 jours seulement")
        let updated = snapshot.setting(78.5, on: today).setting(78, on: today)
        XCTAssertEqual(updated.visible(at: now).map(\.kg), [80, 79, 78], "une pesée par jour")
        let change = updated.change(at: now)
        XCTAssertEqual(change?.kg ?? 0, -2, accuracy: 0.001)
        XCTAssertEqual(change?.days, 20)
        XCTAssertNil(WeightWidgetSnapshot(points: [WeightPoint(day: today, kg: 80)], timeZoneID: "Europe/Paris").change(at: now))
        XCTAssertEqual(snapshot.setting(0, on: today), snapshot)
    }

    func testWeightLoader() async {
        let api = FakeAPI()
        api.on(.get, "/entries", .success(#"{"entries":[{"id":1,"date":"2026-12-10","weight":81.4},{"id":2,"date":"2026-12-11"}]}"#))
        let snapshot = await TrendWidgetLoader.weight(context: makeContext(api: api), targetKg: 78)
        XCTAssertEqual(snapshot?.points, [WeightPoint(day: DayKey("2026-12-10")!, kg: 81.4)])
        XCTAssertEqual(snapshot?.targetKg, 78)
        XCTAssertEqual(api.requests.first?.query["from"], "2026-11-17")
        let unreachable = await TrendWidgetLoader.weight(context: makeContext(api: FakeAPI()), targetKg: nil)
        XCTAssertNil(unreachable, "sans réponse, le widget garde ce qu'il montrait")
    }

    // MARK: Semaine sport

    private func session(_ day: String, _ status: WorkoutStatus) -> WorkoutSession {
        WorkoutSession(id: UUID().uuidString, entryDate: day, status: status)
    }

    func testSportWeek() {
        let week = [session("2026-12-14", .completed), session("2026-12-15", .planned), session("2026-12-16", .inProgress),
                    session("2026-12-18", .planned), session("2026-12-19", .cancelled)]
        let past = [session("2026-12-09", .completed), session("2026-12-01", .completed), session("2026-11-12", .completed)]
        let snapshot = SportWeekSnapshot(week: week, completed: past, today: today, timeZone: TimeZone(identifier: "Europe/Paris")!)
        XCTAssertEqual(snapshot.days.map(\.done), [1, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(snapshot.days.map(\.planned), [0, 0, 1, 0, 1, 0, 0], "la séance manquée mardi ne compte plus")
        XCTAssertEqual(snapshot.totalCount, 3)
        XCTAssertEqual(snapshot.streakWeeks, 3)

        let next = snapshot.current(at: now.addingTimeInterval(7 * 86_400))
        XCTAssertEqual(next.weekStart.rawValue, "2026-12-21")
        XCTAssertEqual(next.doneCount, 0)
        XCTAssertEqual(next.streakWeeks, 3, "la nouvelle semaine vient de commencer")
        XCTAssertEqual(snapshot.current(at: now.addingTimeInterval(14 * 86_400)).streakWeeks, 0)
        XCTAssertEqual(snapshot.current(at: now.addingTimeInterval(86_400)).totalCount, 2)
    }

    func testStreakSurvivesAnEmptyCurrentWeek() {
        let current = today.weekStart
        XCTAssertEqual(SportWeekSnapshot.streak(activeWeeks: [current.adding(days: -7), current.adding(days: -14)], current: current), 2)
        XCTAssertEqual(SportWeekSnapshot.streak(activeWeeks: [current.adding(days: -14)], current: current), 0)
    }
}
