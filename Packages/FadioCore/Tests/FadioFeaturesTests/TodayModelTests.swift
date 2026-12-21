import XCTest
@testable import FadioFeatures

/// Jeudi 17 décembre 2026, 9 h à Paris.
private let thursdayMorning = ISO8601DateFormatter().date(from: "2026-12-17T08:00:00Z")!
private let paris = TimeZone(identifier: "Europe/Paris")!

@MainActor
final class TodayModelTests: XCTestCase {
    private func stubbedServer() -> StubSender {
        let sender = StubSender()
        sender.respond("GET /days/2026-12-17", json: """
        {"date":"2026-12-17","entry":{"date":"2026-12-17","water":0.5,"kcalIn":400},
         "goals":{"kcalIn":2200,"hydration":2.5},"status":{"hydration":{"status":"under","remaining":2.0}}}
        """)
        sender.respond("GET /nutrition/meals", json: #"[{"id":1,"mealSlotKey":"breakfast","items":[{"id":5,"kcal":400}]}]"#)
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"p1","name":"Push","status":"planned","entryDate":"2026-12-17"}]}"#)
        sender.respond("GET /settings", json: #"{"mealSlots":[{"key":"breakfast"},{"key":"lunch"},{"key":"dinner"}]}"#)
        sender.respond("GET /workouts/routines", json: #"{"routines":[{"id":"r1","name":"PPL","days":[{"id":"d1","name":"Push","dayIndex":0},{"id":"d2","name":"Pull","dayIndex":1}]}]}"#)
        sender.respond("GET /data-quality/issues", json: "[]")
        sender.respond("GET /insights", json: "[]")
        return sender
    }

    private func makeModel(_ sender: StubSender, writer: RecordingWriter = RecordingWriter()) -> TodayModel {
        let context = FadioContext.stub(sender, writer: writer, now: { thursdayMorning }, timeZone: paris)
        return TodayModel(context: context, memory: TodayMemory(store: InMemoryTodayStore()))
    }

    func testLoadBuildsTheDay() async {
        let model = makeModel(stubbedServer())
        await model.load()
        XCTAssertEqual(model.day.rawValue, "2026-12-17")
        XCTAssertEqual(model.ring?.goal, 2200)
        XCTAssertEqual(model.plannedSession, SessionRef(id: "p1", name: "Push"))
        XCTAssertEqual(model.programDays.map(\.name), ["Push", "Pull"])
        XCTAssertEqual(model.mealSlotKeys, ["breakfast", "lunch", "dinner"])
        // 9 h, pas de pesée : la carte propose la pesée du matin.
        XCTAssertEqual(model.now, .weighIn)
        XCTAssertTrue(model.feed.contains(.emptySlot(slotKey: "lunch")))
    }

    func testWaterIsOptimisticAndQueued() async {
        let writer = RecordingWriter()
        let model = makeModel(stubbedServer(), writer: writer)
        await model.load()
        let ok = await model.logWater(liters: 0.25)
        XCTAssertTrue(ok)
        XCTAssertEqual(model.waterLiters, 0.75, accuracy: 0.0001)
        XCTAssertEqual(writer.writes.count, 1)
        XCTAssertEqual(writer.writes.first?.request.path, "/quick-entry/log")
        XCTAssertNotNil(writer.writes.first?.request.idempotencyKey)
        XCTAssertTrue(model.feed.contains(.water(liters: 0.75, goalLiters: 2.5)))
    }

    func testWeightRejectsImplausibleValues() async {
        let writer = RecordingWriter()
        let model = makeModel(stubbedServer(), writer: writer)
        let bad = await model.logWeight(kg: 5)
        XCTAssertFalse(bad)
        let good = await model.logWeight(kg: 81.3)
        XCTAssertTrue(good)
        XCTAssertEqual(model.weightKg, 81.3)
        XCTAssertEqual(writer.writes.count, 1)
    }

    func testOfflineKeepsCachedDay() async {
        let sender = stubbedServer()
        let context = FadioContext.stub(sender, now: { thursdayMorning }, timeZone: paris)
        let model = TodayModel(context: context, memory: TodayMemory(store: InMemoryTodayStore()))
        await model.load()
        XCTAssertNotNil(model.summary.value)
        // Le serveur ne répond plus : la journée vient du cache.
        let offline = TodayModel(context: FadioContext(reader: context.reader, writer: RecordingWriter(),
                                                       now: { thursdayMorning }, timeZone: { paris }),
                                 memory: TodayMemory(store: InMemoryTodayStore()))
        sender.respond("GET /days/2026-12-17", status: 503, json: "{}")
        await offline.load()
        XCTAssertEqual(offline.summary.value?.goals?.kcalIn, 2200)
        XCTAssertTrue(offline.summary.isStale)
    }

    func testCannotGoPastToday() async {
        let model = makeModel(stubbedServer())
        XCTAssertFalse(model.canGoForward)
        await model.nextDay()
        XCTAssertEqual(model.day.rawValue, "2026-12-17")
        await model.previousDay()
        XCTAssertEqual(model.day.rawValue, "2026-12-16")
        XCTAssertNil(model.now, "La carte Maintenant n'existe que pour aujourd'hui")
        XCTAssertTrue(model.canGoForward)
    }

    // MARK: Barre

    func testBarWaterWaitsForUndoWindow() async throws {
        let writer = RecordingWriter()
        let model = makeModel(stubbedServer(), writer: writer)
        let router = AppRouter()
        let bar = FadioBarModel(today: model, router: router)
        bar.undoWindow = 60
        bar.text = "500 ml"
        await bar.submit()
        XCTAssertEqual(bar.pending?.intent, .water(liters: 0.5))
        XCTAssertEqual(bar.text, "")
        XCTAssertTrue(writer.writes.isEmpty)
        bar.undo()
        XCTAssertNil(bar.pending)
        XCTAssertTrue(writer.writes.isEmpty)

        bar.text = "82,4 kg"
        await bar.submit()
        await bar.commitNow()
        XCTAssertEqual(writer.writes.count, 1)
        XCTAssertEqual(bar.lastSent, .weight(kg: 82.4))
    }

    func testBarWaterSendsAfterTheWindow() async throws {
        let writer = RecordingWriter()
        let model = makeModel(stubbedServer(), writer: writer)
        let bar = FadioBarModel(today: model, router: AppRouter())
        bar.undoWindow = 0
        bar.text = "eau 300"
        await bar.submit()
        for _ in 0..<50 where writer.writes.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(writer.writes.count, 1)
        XCTAssertNil(bar.pending)
    }

    func testBarChoicesThenPick() async {
        let writer = RecordingWriter()
        let bar = FadioBarModel(today: makeModel(stubbedServer(), writer: writer), router: AppRouter())
        bar.undoWindow = 60
        bar.text = "500"
        await bar.submit()
        XCTAssertEqual(bar.choices, [.water(liters: 0.5), .steps(500)])
        await bar.handle(.steps(500))
        XCTAssertTrue(bar.choices.isEmpty)
        XCTAssertEqual(bar.pending?.intent, .steps(500))
    }

    func testBarRoutesWorkoutsAndFood() async {
        let model = makeModel(stubbedServer())
        await model.load()
        let router = AppRouter()
        let bar = FadioBarModel(today: model, router: router)

        bar.text = "séance"
        await bar.submit()
        XCTAssertEqual(router.liveWorkout, .planned(sessionId: "p1"))
        router.endWorkout()

        bar.text = "pull"
        await bar.submit()
        XCTAssertEqual(router.liveWorkout, .routineDay(routineId: "r1", dayId: "d2", name: "Pull"))
        router.endWorkout()

        bar.text = "bol de céréales"
        await bar.submit()
        XCTAssertEqual(router.sheet, .nutrition(.logMeal(day: DayKey("2026-12-17")!, slotKey: nil, query: "bol de céréales")))

        bar.openCamera()
        XCTAssertEqual(router.sheet, nil)
        XCTAssertEqual(router.fullScreen, .nutrition(.camera(day: DayKey("2026-12-17")!, slotKey: nil, mode: .auto)))
    }

    func testSuggestionsOpenTheRightPlaces() async {
        let model = makeModel(stubbedServer())
        await model.load()
        let router = AppRouter()
        let bar = FadioBarModel(today: model, router: router)
        XCTAssertEqual(bar.suggestions.first, .weighIn)
        await bar.perform(.weighIn)
        XCTAssertEqual(router.sheet, .today(.weight(day: DayKey("2026-12-17")!)))
        await bar.perform(.logMeal(slotKey: "lunch"))
        XCTAssertEqual(router.sheet, .nutrition(.logMeal(day: DayKey("2026-12-17")!, slotKey: "lunch", query: nil)))
    }

    // MARK: Semaine

    func testWeekLoadsAndHandlesMissingOpenAIKey() async {
        let sender = StubSender()
        sender.respond("GET /entries", json: #"[{"date":"2026-12-15","kcalIn":1900}]"#)
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"a","status":"completed","entryDate":"2026-12-15"}]}"#)
        sender.respond("GET /settings", json: "{}")
        sender.respond("GET /workouts/routines", json: "[]")
        sender.respond("GET /insights", json: "[]")
        sender.respond("GET /month-focus", json: #"{"month":"2026-12","focus":"Dormir plus"}"#)
        sender.respond("GET /month-goals", json: #"[{"month":"2026-12","goals":[{"label":"3 séances/sem","done":false}]}]"#)
        sender.respond("POST /insights/generate", status: 503, json: #"{"error":"ai-not-configured"}"#)
        let writer = RecordingWriter()
        let model = WeekModel(context: FadioContext.stub(sender, writer: writer, now: { thursdayMorning }, timeZone: paris))
        XCTAssertEqual(model.weekStart.rawValue, "2026-12-14")
        await model.load()
        XCTAssertEqual(model.days.value?.count, 7)
        XCTAssertEqual(model.days.value?[1].kcalIn, 1900)
        XCTAssertEqual(model.days.value?[1].completed.count, 1)
        XCTAssertEqual(model.insight, .none(canGenerate: true))
        XCTAssertEqual(model.insightWeekStart.rawValue, "2026-12-07")
        XCTAssertEqual(model.monthFocus, "Dormir plus")
        XCTAssertEqual(model.monthGoals.first?.label, "3 séances/sem")

        await model.generateInsight()
        XCTAssertEqual(model.insight, .needsOpenAIKey)

        await model.toggleGoal(at: 0)
        XCTAssertEqual(model.monthGoals.first?.done, true)
        XCTAssertEqual(writer.writes.last?.request.path, "/month-goals/2026-12")

        await model.nextWeek()
        XCTAssertEqual(model.weekStart.rawValue, "2026-12-14", "Pas de semaine future")
        await model.previousWeek()
        XCTAssertEqual(model.weekStart.rawValue, "2026-12-07")
        XCTAssertEqual(model.insightWeekStart.rawValue, "2026-12-07")
    }

    // MARK: Feuilles

    func testDraftDecision() async {
        let sender = StubSender()
        sender.respond("GET /mcp/drafts", json: #"{"draft":{"id":"d1","fingerprint":"fp","kind":"workout","status":"pending","expectedUserId":"me","payload":{"name":"Push"}}}"#)
        sender.respond("POST /mcp/drafts", json: #"{"ok":true}"#)
        let memory = TodayMemory(store: InMemoryTodayStore())
        let model = DraftModel(id: "d1", context: FadioContext.stub(sender), memory: memory, userId: "me")
        await model.load()
        XCTAssertTrue(model.canDecide)
        XCTAssertEqual(memory.pendingDraftIDs, ["d1"])
        await model.decide(approve: true)
        XCTAssertEqual(model.outcome, .approved)
        XCTAssertFalse(model.canDecide)
        XCTAssertTrue(memory.pendingDraftIDs.isEmpty)

        let ignored = DraftModel(id: "d1", context: FadioContext.stub(sender), memory: memory, userId: "me")
        await ignored.load()
        sender.respond("POST /mcp/drafts", status: 400, json: "{}")
        await ignored.decide(approve: false)
        XCTAssertEqual(ignored.outcome, .declined)
        XCTAssertTrue(memory.pendingDraftIDs.isEmpty)

        let other = DraftModel(id: "d1", context: FadioContext.stub(sender), memory: memory, userId: "someone-else")
        await other.load()
        XCTAssertFalse(other.canDecide)
        XCTAssertTrue(other.belongsToAnotherAccount)
    }

    func testDataQualityResolveAndSnooze() async {
        let sender = StubSender()
        sender.respond("GET /data-quality/issues", json: #"{"issues":[{"id":"a","status":"open"},{"id":"b","status":"open"},{"id":"c","status":"resolved"}]}"#)
        let writer = RecordingWriter()
        let model = DataQualityModel(context: FadioContext.stub(sender, writer: writer, now: { thursdayMorning }, timeZone: paris))
        await model.load()
        XCTAssertEqual(model.issues.value?.map(\.id), ["a", "b"])
        await model.resolve("a", note: "  ")
        await model.snooze("b")
        XCTAssertEqual(model.issues.value?.map(\.id), [])
        XCTAssertEqual(writer.writes.map(\.request.path), ["/data-quality/issues/a/resolve", "/data-quality/issues/b/snooze"])
    }

    func testDataQualityShowsOnlyWhatTheUserCanFixAndConfirmsForGood() async {
        let sender = StubSender()
        sender.respond("GET /data-quality/issues", json: #"{"issues":[{"id":"w","issueType":"outlier_value","audience":"user","status":"open","entityId":"2026-12-12","payload":{"field":"weight","value":96.8,"previousValue":78.4,"previousDate":"2026-12-10","date":"2026-12-12","source":"manual"}},{"id":"s","issueType":"missing_sync","audience":"system","status":"open"},{"id":"h","issueType":"stale_weight","status":"open"}]}"#)
        let writer = RecordingWriter()
        let model = DataQualityModel(context: FadioContext.stub(sender, writer: writer, now: { thursdayMorning }, timeZone: paris))
        await model.load()
        XCTAssertEqual(model.issues.value?.map(\.id), ["w"])
        let issue = model.issues.value?.first
        XCTAssertEqual(issue?.field, "weight")
        XCTAssertEqual(issue?.value, 96.8)
        XCTAssertEqual(issue?.previousValue, 78.4)
        XCTAssertEqual(issue?.date, "2026-12-12")
        XCTAssertEqual(issue?.source, "manual")

        await model.confirm("w")
        XCTAssertEqual(model.issues.value?.map(\.id), [])
        XCTAssertEqual(writer.writes.map(\.request.path), ["/data-quality/issues/w/snooze"])
        XCTAssertTrue(String(decoding: writer.writes.first?.request.body ?? Data(), as: UTF8.self).contains("2099-12-31"))
    }

    func testHydrationGoal() async {
        let sender = StubSender()
        sender.respond("GET /hydration-goal", json: #"{"goal":2.5}"#)
        let writer = RecordingWriter()
        let model = HydrationGoalModel(context: FadioContext.stub(sender, writer: writer))
        await model.load()
        XCTAssertEqual(model.goal.value, 2.5)
        await model.set(liters: 3)
        XCTAssertEqual(model.goal.value, 3)
        XCTAssertEqual(writer.writes.count, 1)
    }
}
