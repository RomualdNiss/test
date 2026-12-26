import XCTest
@testable import FadioFeatures

/// Samedi 26 décembre 2026, 8 h à Paris.
private let saturdayMorning = ISO8601DateFormatter().date(from: "2026-12-26T07:00:00Z")!
private let paris = TimeZone(identifier: "Europe/Paris")!
private let today = DayKey("2026-12-26")!
private let yesterday = DayKey("2026-12-25")!

final class BarPhraseTests: XCTestCase {
    private let programs = [
        BarProgramDay(routineId: "r1", dayId: "d1", name: "Push", routineName: "PPL"),
        BarProgramDay(routineId: "r2", dayId: "d2", name: "Lundi", routineName: "Maison"),
    ]

    private func read(_ text: String, programs: [BarProgramDay] = []) -> BarReading {
        BarPhrase.read(text, programs: programs, today: today)
    }

    private func plan(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> BarPlan {
        guard case .plan(let plan) = read(text) else {
            XCTFail("« \(text) » devait donner des lignes : \(read(text))", file: file, line: line)
            return BarPlan(lines: [], foodDay: today)
        }
        return plan
    }

    // MARK: Le jour

    func testOneThingToday() {
        XCTAssertEqual(plan("500 ml").lines, [BarLine(id: 0, intent: .water(liters: 0.5), day: today)])
        XCTAssertEqual(plan("j'ai bu 500 ml aujourd'hui").lines.first?.day, today)
    }

    func testDaysInWords() {
        XCTAssertEqual(plan("82 kg hier").lines, [BarLine(id: 0, intent: .weight(kg: 82), day: yesterday)])
        XCTAssertEqual(plan("hier soir 500 ml").lines, [BarLine(id: 0, intent: .water(liters: 0.5), day: yesterday, moment: .evening)])
        XCTAssertEqual(plan("avant-hier 9000 pas").lines.first?.day.rawValue, "2026-12-24")
        XCTAssertEqual(plan("avant hier 9000 pas").lines.first?.day.rawValue, "2026-12-24")
        XCTAssertEqual(plan("82 kg lundi").lines.first?.day.rawValue, "2026-12-21")
        XCTAssertEqual(plan("82 kg samedi").lines.first?.day.rawValue, "2026-12-19", "le samedi d'avant, pas aujourd'hui")
        XCTAssertEqual(plan("82 kg yesterday").lines.first?.day, yesterday)
    }

    func testABareNumberStillAsks() {
        XCTAssertEqual(read("500 hier"), .single(.choose(number: 500, options: [.water(liters: 0.5), .steps(500)]), day: yesterday))
    }

    // MARK: Plusieurs choses

    func testSeveralThingsWithTheirOwnDay() {
        XCTAssertEqual(plan("82 kg et 500 ml hier soir").lines, [
            BarLine(id: 0, intent: .weight(kg: 82), day: today),
            BarLine(id: 1, intent: .water(liters: 0.5), day: yesterday, moment: .evening),
        ])
    }

    func testALeadingDayAppliesToEverything() {
        XCTAssertEqual(plan("hier, 82 kg et 500 ml").lines.map(\.day), [yesterday, yesterday])
    }

    func testDictationWithoutSeparator() {
        XCTAssertEqual(plan("82 kg 500 ml 10 000 pas").lines.map(\.intent), [.weight(kg: 82), .water(liters: 0.5), .steps(10_000)])
    }

    func testCommasDoNotCutDecimals() {
        XCTAssertEqual(plan("82,4 kg, 1,5 l").lines.map(\.intent), [.weight(kg: 82.4), .water(liters: 1.5)])
        XCTAssertEqual(plan("un litre et demi").lines.map(\.intent), [.water(liters: 1.5)])
        XCTAssertEqual(plan("500 ml et un verre").lines.map(\.intent), [.water(liters: 0.5), .water(liters: 0.25)])
    }

    func testFoodIsKeptForTheSearch() {
        let mixed = plan("500 ml et 2 œufs")
        XCTAssertEqual(mixed.lines.map(\.intent), [.water(liters: 0.5)])
        XCTAssertEqual(mixed.food, "2 œufs")
        XCTAssertEqual(mixed.foodDay, today)
        XCTAssertEqual(read("2 œufs et un café"), .single(.food(query: "2 œufs et un café"), day: today), "que des aliments : une seule recherche")
        XCTAssertEqual(read("banane hier"), .single(.food(query: "banane"), day: yesterday))
    }

    func testAnUnclearNumberIsNeverGuessed() {
        XCTAssertEqual(read("82 kg et 500"), .single(.food(query: "82 kg et 500"), day: today))
    }

    // MARK: Séances, sommeil, jeûne

    func testProgramsWinOverDays() {
        guard case .single(.startProgramDay(let day), _) = read("lundi", programs: programs) else { return XCTFail("programme attendu") }
        XCTAssertEqual(day.dayId, "d2")
        XCTAssertEqual(read("séance"), .single(.startWorkout, day: today))
        XCTAssertEqual(read("séance hier"), .single(.food(query: "séance"), day: yesterday), "une séance passée ne se démarre pas")
    }

    func testSleep() {
        XCTAssertEqual(plan("dormi 7h30").lines.map(\.intent), [.sleep(hours: 7.5)])
        XCTAssertEqual(plan("j'ai dormi 7 heures et demie").lines.map(\.intent), [.sleep(hours: 7.5)])
        XCTAssertEqual(plan("8 h de sommeil").lines.map(\.intent), [.sleep(hours: 8)])
        XCTAssertEqual(plan("dormi 7 h hier soir").lines, [BarLine(id: 0, intent: .sleep(hours: 7), day: today)])
        XCTAssertEqual(plan("82 kg et dormi 7 h 30").lines.map(\.intent), [.weight(kg: 82), .sleep(hours: 7.5)])
        XCTAssertEqual(read("dormi 30 h"), .single(.food(query: "dormi 30 h"), day: today))
    }

    func testFasting() {
        XCTAssertEqual(plan("commencer un jeûne").lines.map(\.intent), [.startFast])
        XCTAssertEqual(plan("fin du jeûne").lines.map(\.intent), [.endFast])
        XCTAssertEqual(read("jeûne"), .single(.food(query: "jeûne"), day: today), "le mot seul ouvre l'écran, il ne lance rien")
    }

    // MARK: Questions

    func testQuestions() {
        let expected: [String: BarQuestion] = [
            "protéines restantes": .protein, "combien de calories il me reste ?": .kcal, "il me reste combien de protéines": .protein,
            "protéines": .protein, "combien d'eau": .water, "combien de pas": .steps, "quel est mon poids": .weight, "poids": .weight,
            "ma dernière séance": .lastWorkout, "how much protein left": .protein, "calories left": .kcal,
        ]
        for (text, question) in expected {
            XCTAssertEqual(read(text), .question(question), text)
        }
    }

    func testNotQuestions() {
        XCTAssertEqual(plan("eau").lines.map(\.intent), [.water(liters: 0.25)])
        XCTAssertEqual(plan("9000 pas").lines.map(\.intent), [.steps(9000)])
        XCTAssertNil(BarQuestion.parse("pas de sucre"))
        XCTAssertNil(BarQuestion.parse("barre protéines chocolat"))
        XCTAssertNil(BarQuestion.parse("lancer la séance"))
        XCTAssertEqual(read("   "), .empty)
    }

    func testAnswerNumbers() {
        let left = BarAnswer(question: .protein, done: 92, goal: 150, remaining: 58)
        XCTAssertEqual(left.headline, 58)
        XCTAssertEqual(left.fraction ?? 0, 92.0 / 150, accuracy: 0.0001)
        let over = BarAnswer(question: .protein, done: 160, goal: 150, remaining: -10)
        XCTAssertEqual(over.headline, 0, "jamais un reste négatif")
        XCTAssertEqual(over.fraction, 1)
        let noGoal = BarAnswer(question: .water, done: 1.2, goal: 0, remaining: 1)
        XCTAssertEqual(noGoal.headline, 1.2)
        XCTAssertNil(noGoal.fraction)
        XCTAssertTrue(BarAnswer(question: .weight).isEmpty)
    }
}

@MainActor
final class BarModelPhraseTests: XCTestCase {
    private func meals(_ days: [String], extra: String = "") -> String {
        let list = days.enumerated().map { index, day in
            """
            {"id":\(index + 1),"date":"\(day)","mealSlotKey":"breakfast","items":[{"id":\(index + 1),"name":"Flocons","grams":60,"kcal":220}]}
            """
        }
        return "[" + list.joined(separator: ",") + "]"
    }

    private func make(mealsJSON: String = "[]") -> (FadioBarModel, RecordingWriter, AppRouter) {
        let sender = StubSender()
        sender.respond("GET /days/2026-12-26", json: #"{"date":"2026-12-26","entry":{"date":"2026-12-26","water":0.5},"goals":{"kcalIn":2200,"hydration":2.5}}"#)
        sender.respond("GET /nutrition/meals", json: mealsJSON)
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[]}"#)
        sender.respond("GET /settings", json: #"{"mealSlots":[{"key":"breakfast"},{"key":"lunch"},{"key":"dinner"}]}"#)
        sender.respond("GET /workouts/routines", json: #"{"routines":[]}"#)
        sender.respond("GET /data-quality/issues", json: "[]")
        sender.respond("GET /insights", json: "[]")
        let writer = RecordingWriter()
        let context = FadioContext.stub(sender, writer: writer, now: { saturdayMorning }, timeZone: paris)
        let router = AppRouter()
        let bar = FadioBarModel(today: TodayModel(context: context, memory: TodayMemory(store: InMemoryTodayStore())), router: router)
        bar.undoWindow = 60
        return (bar, writer, router)
    }

    func testEverythingLeavesTogetherAndUndoesTogether() async {
        let (bar, writer, _) = make()
        bar.text = "82 kg et 500 ml"
        await bar.submit()
        XCTAssertEqual(bar.pending?.lines.count, 2)
        XCTAssertEqual(bar.text, "")
        bar.undo()
        await bar.commitNow()
        XCTAssertTrue(writer.writes.isEmpty)

        bar.text = "82 kg et 500 ml"
        await bar.submit()
        await bar.commitNow()
        XCTAssertEqual(writer.writes.count, 2)
        XCTAssertNil(bar.error)
    }

    func testALineCanBeRemovedOrCorrected() async throws {
        let (bar, writer, _) = make()
        bar.text = "82 kg et 500 ml"
        guard case .plan(let plan) = bar.reading else { return XCTFail("lignes attendues") }
        bar.remove(plan.lines[0])
        var water = plan.lines[1]
        water.intent = .water(liters: 0.75)
        water.day = yesterday
        bar.correct(water)
        guard case .plan(let changed) = bar.reading else { return XCTFail("lignes attendues") }
        XCTAssertEqual(changed.lines, [water])
        await bar.submit()
        await bar.commitNow()
        XCTAssertEqual(writer.writes.count, 1)
        XCTAssertEqual(bar.lastSent, .water(liters: 0.75))

        // Une autre phrase repart de zéro.
        bar.text = "82 kg et 300 ml"
        guard case .plan(let fresh) = bar.reading else { return XCTFail("lignes attendues") }
        XCTAssertEqual(fresh.lines.count, 2)
        fresh.lines.forEach { bar.remove($0) }
        XCTAssertEqual(bar.reading, .empty, "tout retiré : le champ se vide")
    }

    func testFoodOpensAfterTheRestIsLogged() async {
        let (bar, _, router) = make()
        bar.text = "500 ml et 2 œufs"
        await bar.submit()
        XCTAssertEqual(bar.pending?.intent, .water(liters: 0.5))
        XCTAssertEqual(router.sheet, .nutrition(.logMeal(day: today, slotKey: nil, query: "2 œufs")))
    }

    func testAQuestionWritesNothing() async {
        let (bar, writer, router) = make()
        bar.text = "protéines restantes"
        await bar.submit()
        XCTAssertNil(bar.pending)
        XCTAssertNil(router.sheet)
        XCTAssertEqual(bar.text, "protéines restantes")
        XCTAssertTrue(writer.writes.isEmpty)
    }

    func testFastingGoesThroughTheHook() async {
        let (bar, _, _) = make()
        var calls: [Bool] = []
        bar.setFasting = { start in
            calls.append(start)
            return true
        }
        bar.text = "commencer un jeûne"
        await bar.submit()
        await bar.commitNow()
        XCTAssertEqual(calls, [true])
    }

    func testUsualBreakfastNeedsThreeTimes() async {
        let (rare, _, _) = make(mealsJSON: meals(["2026-12-24", "2026-12-25"]))
        await rare.loadHabits()
        XCTAssertNil(rare.usualMeal, "deux fois, ce n'est pas une habitude")

        let (bar, _, _) = make(mealsJSON: meals(["2026-12-23", "2026-12-24", "2026-12-25"]))
        await bar.loadHabits()
        XCTAssertEqual(bar.usualMeal?.slotKey, "breakfast")
        var logged: [String] = []
        bar.logUsualMeal = { meal, slot, day in
            logged.append("\(slot) \(day.rawValue) \(meal.itemNames.joined())")
            return true
        }
        bar.addUsualMeal()
        XCTAssertNil(bar.usualMeal, "déjà noté : la ligne disparaît")
        bar.undo()
        XCTAssertNotNil(bar.usualMeal, "annulé : elle revient")
        bar.addUsualMeal()
        await bar.commitNow()
        XCTAssertEqual(logged, ["breakfast 2026-12-26 Flocons"])
        XCTAssertNil(bar.usualMeal)
    }

    func testPastSessionsAreFoundByExercise() async {
        let sender = StubSender()
        sender.respond("GET /workouts/exercises", json: #"{"exercises":[{"id":"e1","name":"Développé couché"}]}"#)
        sender.respond("GET /workouts/routines", json: #"{"routines":[]}"#)
        sender.respond("GET /workouts/sessions", json: """
        {"sessions":[
         {"id":"s1","name":"Push","status":"completed","entryDate":"2026-12-14","exercises":[{"id":"x1","exerciseId":"e1","customName":"Développé couché","sets":[{"id":"a","reps":10,"weightKg":70,"completed":true}]}]},
         {"id":"s2","name":"Push","status":"completed","entryDate":"2026-12-21","exercises":[{"id":"x2","exerciseId":"e1","customName":"Développé couché","sets":[{"id":"b","reps":12,"weightKg":40,"setType":"warmup","completed":true},{"id":"c","reps":8,"weightKg":80,"completed":true}]}]}
        ]}
        """)
        let search = GlobalSearchModel(context: FadioContext.stub(sender, now: { saturdayMorning }, timeZone: paris))
        await search.load()
        XCTAssertEqual(search.sessionHits(for: "dév").map(\.id), [
            SearchHit.session(id: "s2", name: "", day: nil, with: nil).id, SearchHit.session(id: "s1", name: "", day: nil, with: nil).id,
        ], "les plus récentes d'abord")
        XCTAssertEqual(search.lastSets["e1"]?.weightKg, 80)
        XCTAssertEqual(search.lastSets["e1"]?.reps, 8)
        XCTAssertTrue(search.sessionHits(for: "dé").isEmpty, "deux lettres : trop vague pour fouiller les séances")
    }
}
