import XCTest
@testable import FadioFeatures

// Lot Profil de la refonte : série, tendance du poids, mensurations, récap et objectifs du mois,
// journal, coach, réglages sur l'iPhone (cycle, vacances, rappels) et imports d'historique.

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

private func day(_ text: String) -> DayKey { DayKey(text)! }

/// Jeudi 17 décembre 2026, 11 h à Paris.
private let thursday = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
private let paris = TimeZone(identifier: "Europe/Paris")!

private func context(_ sender: StubSender = StubSender(), writer: RecordingWriter = RecordingWriter()) -> FadioContext {
    FadioContext.stub(sender, writer: writer, now: { thursday }, timeZone: paris)
}

private func entries(_ json: String) throws -> [DayEntry] {
    try decode(LenientList<DayEntry>.self, json).items
}

final class ProfileDayMathTests: XCTestCase {
    func testMonthBoundsAndNeighbours() {
        let december = MonthKey("2026-12")!
        XCTAssertEqual(DayMath.firstDay(of: december).rawValue, "2026-12-01")
        XCTAssertEqual(DayMath.lastDay(of: december).rawValue, "2026-12-31")
        XCTAssertEqual(DayMath.previous(december).rawValue, "2026-11")
        XCTAssertEqual(DayMath.next(december).rawValue, "2027-01")
        XCTAssertEqual(DayMath.days(of: MonthKey("2028-02")!).count, 29)
        XCTAssertEqual(DayMath.days(from: day("2026-12-01"), to: day("2026-12-17")), 16)
        XCTAssertEqual(DayMath.days(from: day("2026-12-17"), to: day("2026-12-01")), -16)
    }
}

final class ProfileStreakAndTrendTests: XCTestCase {
    func testStreakCalendarShowsWorkoutsRestLoggedAndFuture() throws {
        let list = try entries("""
        [{"date":"2026-12-07","kcalIn":1900},
         {"date":"2026-12-08","restDay":true},
         {"date":"2026-12-09","session":"Course","sessionDurationMin":30},
         {"date":"2026-12-10"}]
        """)
        let days = StreakCalendar.days(entries: list, workoutDays: [day("2026-12-14")], today: day("2026-12-17"),
                                       weekStart: day("2026-12-14"))
        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(days.first?.day.rawValue, "2026-12-07")
        XCTAssertEqual(days.map(\.state).prefix(4), [.logged, .rest, .workout, .empty], "une ligne vide ne compte pas")
        XCTAssertEqual(days[7].state, .workout)
        XCTAssertTrue(days[10].isToday)
        XCTAssertEqual(days[11].state, .future)
    }

    func testWeightTrendAveragesSevenDaysAndComparesThirtyDaysBack() {
        func point(_ d: String, _ kg: Double) -> ProfileWeightPoint { ProfileWeightPoint(day: day(d), kg: kg, bodyFatPercent: nil, waistCm: nil) }
        let points = [point("2026-11-12", 70.0), point("2026-11-16", 70.4), point("2026-12-01", 69.9),
                      point("2026-12-12", 69.2), point("2026-12-15", 69.0), point("2026-12-17", 68.6)]
        let summary = try? XCTUnwrap(ProfileWeightTrend.summary(points, today: day("2026-12-17")))
        XCTAssertEqual(summary?.latest.kg, 68.6)
        // 7 jours finissant le 17 : 69,2 ; 69,0 ; 68,6.
        XCTAssertEqual(summary?.average7 ?? 0, 68.933, accuracy: 0.001)
        // 7 jours finissant le 17 novembre : 70,0 ; 70,4.
        XCTAssertEqual(summary?.change30 ?? 0, 68.933 - 70.2, accuracy: 0.001)
        XCTAssertEqual(summary?.weeklyRate ?? 0, (68.933 - 70.2) / 30 * 7, accuracy: 0.001)
        XCTAssertEqual(ProfileWeightTrend.smoothed(points).count, points.count)
        XCTAssertNil(ProfileWeightTrend.summary([], today: day("2026-12-17")))
    }

    func testMeasurementsKeepLastValueAndChange() throws {
        let list = try entries("""
        [{"date":"2026-12-15","waistCm":78,"bodyFatPercent":22},
         {"date":"2026-11-01","waistCm":82,"armCm":30},
         {"date":"2026-12-01","hipsCm":96}]
        """)
        let changes = Measurements.changes(list)
        XCTAssertEqual(changes.map(\.kind), [.waist, .hips, .arm, .bodyFat])
        XCTAssertEqual(changes[0].latest, 78)
        XCTAssertEqual(changes[0].delta, -4)
        XCTAssertNil(changes[1].delta, "une seule mesure : pas d'écart")
    }
}

final class ProfileMonthGoalTests: XCTestCase {
    private let december = MonthKey("2026-12")!

    func testMonthGoalDecodesFullShapeLegacyAndRoundTrips() throws {
        let list = try decode(MonthGoalDocumentList.self, """
        {"months":[{"month":"2026-12","reviewedAt":null,"goals":[
          {"id":"a","title":"12 séances","priority":"primary","type":"auto","metric":"sessions","target":12,"futureField":1},
          {"label":"Préparer mes déjeuners","done":true},
          {"title":""},
          {"id":"c","title":"Lire 2 livres","type":"number","target":2,"value":1,"unit":"livres"}
        ]}]}
        """)
        let goals = try XCTUnwrap(list.document(for: december)?.goals)
        XCTAssertEqual(goals.count, 3, "un objectif sans titre est ignoré")
        XCTAssertEqual(goals[0].kind, .auto)
        XCTAssertEqual(goals[0].priorityValue, .primary)
        XCTAssertEqual(goals[1].outcomeValue, .achieved)
        XCTAssertEqual(goals[1].kind, .check)
        XCTAssertEqual(goals[2].kind, .number)

        let request = try Endpoints.saveMonthGoalDocument(goals, for: december)
        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.path, "/month-goals/2026-12")
        let body = try XCTUnwrap(request.body.map { String(decoding: $0, as: UTF8.self) })
        XCTAssertTrue(body.contains(#""metric":"sessions""#))
        XCTAssertTrue(body.contains(#""unit":"livres""#))
        XCTAssertTrue(body.contains(#""outcome":"achieved""#))
    }

    func testRecapCountsSessionsStepsAndWeightLikeTheWeb() throws {
        let ctx = context()
        let list = try entries("""
        [{"date":"2026-12-01","steps":8000,"kcalIn":2000,"weight":70.0},
         {"date":"2026-12-02","steps":0,"kcalIn":1800,"session":"Course","sessionDurationMin":40},
         {"date":"2026-12-03","steps":10000,"kcalIn":3000,"weight":69.5,"excludeFromStats":true},
         {"date":"2026-12-04","steps":6000,"weight":69.4},
         {"date":"2026-11-30","steps":20000}]
        """)
        let sessions = try decode(WorkoutSessionPage.self, """
        {"sessions":[{"id":"s1","entryDate":"2026-12-01","status":"completed","durationSec":3600},
                     {"id":"s2","entryDate":"2026-12-04","status":"completed","durationSec":1800},
                     {"id":"s3","entryDate":"2026-12-05","status":"planned"}]}
        """).sessions
        let recap = MonthRecapBuilder.build(month: december, entries: list, sessions: sessions, lastDay: day("2026-12-17"), context: ctx)
        XCTAssertEqual(recap.days, 17)
        XCTAssertEqual(recap.sessions, 3, "la séance notée au journal compte, la séance prévue non")
        XCTAssertEqual(recap.activeDays, 3)
        XCTAssertEqual(recap.longestStreak, 2)
        XCTAssertEqual(recap.durationMin, 130)
        XCTAssertEqual(recap.stepsAvg, 7000, "jours renseignés seulement, jour exclu ignoré")
        XCTAssertEqual(recap.kcalInAvg, 1900)
        XCTAssertEqual(recap.weightStart, 70.0)
        XCTAssertEqual(recap.weightEnd, 69.4)
        XCTAssertEqual(recap.value(for: "durationHours"), 2.2)
        XCTAssertNil(recap.value(for: "volumeKg"), "l'app ne mesure pas le volume ici")
    }

    func testEvaluationOutcomesProgressAndCarryOver() {
        let recap = MonthRecap(month: december, days: 17, sessions: 9, activeDays: 9, durationMin: 540, stepsAvg: 7600,
                               kcalInAvg: 2050, weightStart: 70, weightEnd: 68.8, longestStreak: 2, loggedDays: 17)
        let sessions = MonthGoal(id: "a", title: "12 séances", priority: .primary, kind: .auto, metric: "sessions", target: 12)
        let weight = MonthGoal(id: "b", title: "68 kg", kind: .auto, metric: "weightEnd", target: 68.0)
        let check = MonthGoal(id: "c", title: "Course", priority: .secondary)

        let running = MonthGoalRules.evaluate(sessions, recap: recap, finished: false)
        XCTAssertEqual(running.status, .inProgress)
        XCTAssertEqual(running.progress, 0.75, accuracy: 0.0001)
        XCTAssertTrue(MonthGoalRules.isOnTrack(running, goal: sessions, elapsed: 17.0 / 31.0))
        XCTAssertEqual(MonthGoalRules.evaluate(sessions, recap: recap, finished: true).status, .partial)
        XCTAssertEqual(MonthGoalRules.evaluate(weight, recap: recap, finished: true).status, .partial, "68,8 ≤ 68 × 1,03")
        XCTAssertEqual(MonthGoalRules.evaluate(check, recap: recap, finished: true).status, .pending)
        XCTAssertEqual(MonthGoalRules.outcome(value: 71, target: 68, direction: .atMost), .missed)
        XCTAssertEqual(MonthGoalRules.outcome(value: 69, target: 68, direction: .atMost), .partial)
        XCTAssertEqual(MonthGoalRules.outcome(value: 8, target: 12, direction: .atLeast), .missed)

        let summary = MonthGoalRules.summary([sessions, weight, check], recap: recap, finished: true, elapsed: 1)
        XCTAssertEqual(summary.total, 3)
        XCTAssertEqual(summary.score, 1.0)

        XCTAssertEqual(MonthGoalRules.ordered([check, weight, sessions]).map(\.id), ["a", "c", "b"])

        var done = check
        done.outcome = MonthGoal.Outcome.achieved.rawValue
        let carried = MonthGoalRules.carryOver([sessions, done], recap: recap, idPrefix: "carry")
        XCTAssertEqual(carried.map(\.title), ["12 séances"])
        XCTAssertEqual(carried.first?.id, "carry-1")
        XCTAssertNil(carried.first?.outcome)
    }

    @MainActor
    func testModelLoadsDemoAndWritesWholeList() async throws {
        let writer = RecordingWriter()
        let ctx = FadioContext(reader: CachingReader(sender: DemoServer.querySender(now: thursday, timeZone: paris),
                                                     cache: MemoryResponseCache(), now: { thursday }),
                               writer: writer, now: { thursday }, timeZone: { paris })
        let model = MonthGoalsModel(context: ctx)
        await model.load()
        XCTAssertNil(model.document.error)
        XCTAssertEqual(model.goals.map(\.id), ["dec-1", "dec-2"])
        XCTAssertNotNil(model.recap)
        // Novembre : 13 séances pour 12 visées (atteint) ; « Reprendre la course » manqué, à reprendre.
        XCTAssertEqual(model.carryOverCandidates.map(\.title), ["Reprendre la course"])
        let added = await model.add(title: "Dormir 7 h", priority: .bonus, metric: nil, target: nil, label: "monthGoals")
        XCTAssertTrue(added)
        XCTAssertEqual(model.goals.count, 3)
        XCTAssertEqual(writer.writes.last?.request.path, "/month-goals/\(MonthKey(ctx.today).rawValue)")
        let empty = await model.add(title: "  ", priority: .bonus, metric: nil, target: nil)
        XCTAssertFalse(empty)
    }
}

final class ProfileJournalCoachTests: XCTestCase {
    func testRowsMergeSessionsAndEntriesNewestFirst() throws {
        let ctx = context()
        let list = try entries("""
        [{"date":"2026-12-15","kcalIn":2000,"water":1.5,"otherDrink":0.5,"notes":"  Bien dormi "},
         {"date":"2026-12-14"},
         {"date":"2026-12-13","restDay":true}]
        """)
        let sessions = try decode(WorkoutSessionPage.self, """
        {"sessions":[{"id":"s1","name":"Push","entryDate":"2026-12-16","status":"completed"}]}
        """).sessions
        let rows = JournalBuilder.rows(entries: list, sessionsByDay: WorkoutDays.byDay(sessions, context: ctx))
        XCTAssertEqual(rows.map(\.day.rawValue), ["2026-12-16", "2026-12-15", "2026-12-13"], "une ligne vide disparaît")
        XCTAssertEqual(rows[0].workouts, ["Push"])
        XCTAssertEqual(rows[1].water, 2.0)
        XCTAssertEqual(rows[1].notes, "Bien dormi")
        XCTAssertTrue(rows[2].isRest)

        let cells = JournalBuilder.calendar(month: MonthKey("2026-12")!, rows: rows, today: day("2026-12-17"), context: ctx)
        XCTAssertEqual(cells.count % 7, 0)
        XCTAssertNil(cells[0], "le 1er décembre 2026 est un mardi")
        XCTAssertEqual(cells[1]?.day.rawValue, "2026-12-01")
        XCTAssertEqual(cells.compactMap { $0 }.first { $0.day == day("2026-12-16") }?.hasWorkout, true)
        XCTAssertEqual(cells.compactMap { $0 }.first { $0.day == day("2026-12-18") }?.isFuture, true)

        let csv = JournalCSV.make(rows, columns: [.kcal, .workout, .notes])
        XCTAssertEqual(csv, "date,kcal,workout,notes\n2026-12-13,,,\n2026-12-15,2000,,Bien dormi\n2026-12-16,,Push,\n")
        XCTAssertEqual(JournalCSV.escape("a, \"b\""), "\"a, \"\"b\"\"\"")
    }

    @MainActor
    func testColumnsKeepOrderAndAtLeastOne() async {
        let model = JournalModel(context: context())
        model.toggle(.sleep)
        XCTAssertEqual(model.columns, [.kcal, .steps, .weight, .workout, .sleep])
        for column in [JournalColumn.kcal, .steps, .weight, .workout] { model.toggle(column) }
        XCTAssertEqual(model.columns, [.sleep])
        model.toggle(.sleep)
        XCTAssertEqual(model.columns, [.sleep], "il reste toujours une colonne")
        model.toggle(.kcal)
        XCTAssertEqual(model.columns, [.sleep, .kcal], "une colonne ajoutée arrive à la fin")
    }

    @MainActor
    func testJournalAndCoachLoadFromDemo() async {
        let ctx = FadioContext(reader: CachingReader(sender: DemoServer.querySender(now: thursday, timeZone: paris),
                                                     cache: MemoryResponseCache(), now: { thursday }),
                               writer: RecordingWriter(), now: { thursday }, timeZone: { paris })
        let journal = JournalModel(context: ctx)
        await journal.load()
        XCTAssertGreaterThanOrEqual(journal.rows.value?.count ?? 0, 30)
        XCTAssertTrue(journal.rows.value?.contains { $0.hasWorkout } ?? false)
        await journal.loadMore()
        XCTAssertGreaterThan(journal.rows.value?.count ?? 0, 30)
        let coach = WeeklyCoachModel(context: ctx)
        await coach.load()
        XCTAssertEqual(coach.latest?.periodStart, "2026-12-07")
        let home = YouHomeModel(context: ctx)
        await home.load()
        XCTAssertEqual(home.records.value, 3)
        XCTAssertEqual(home.streakDays.count, 14)
        XCTAssertNotNil(home.weightTrend?.average7)
    }

    func testCoachKeepsWeeklyNewestFirst() throws {
        let list = try decode(LooseList<Insight>.self, """
        {"insights":[{"id":"a","periodType":"weekly","periodStart":"2026-11-30"},
                     {"id":"m","periodType":"monthly","periodStart":"2026-11-01"},
                     {"id":"b","periodType":"weekly","periodStart":"2026-12-07"}]}
        """)
        XCTAssertEqual(CoachOrdering.newestFirst(list.items).map(\.id), ["b", "a"])
    }
}

final class ProfileDeviceStoreTests: XCTestCase {
    func testCyclePhasesAndNextPeriod() {
        let settings = CycleSettings(enabled: true, lastPeriodStart: day("2026-12-09"), cycleLength: 28, periodLength: 5)
        XCTAssertEqual(CycleRules.spans(settings).map(\.days), [5, 7, 3, 13])
        let status = CycleRules.status(settings, today: day("2026-12-17"))
        XCTAssertEqual(status?.dayOfCycle, 9)
        XCTAssertEqual(status?.phase, .follicular)
        XCTAssertEqual(status?.nextPeriod.rawValue, "2027-01-06")
        // Un cycle plus tard, sans nouvelle date : la phase se répète.
        XCTAssertEqual(CycleRules.status(settings, today: day("2027-01-10"))?.dayOfCycle, 5)
        XCTAssertEqual(CycleRules.status(settings, today: day("2027-01-10"))?.phase, .menstrual)
        XCTAssertEqual(CycleRules.status(settings, today: day("2026-12-22"))?.phase, .ovulation)
        XCTAssertNil(CycleRules.status(CycleSettings(enabled: false, lastPeriodStart: day("2026-12-09")), today: day("2026-12-17")))
    }

    func testVacationStates() {
        let today = day("2026-12-17")
        XCTAssertEqual(VacationRules.state(VacationSettings(), today: today), .off)
        XCTAssertEqual(VacationRules.state(VacationSettings(start: day("2026-12-23"), end: day("2027-01-03")), today: today), .scheduled)
        XCTAssertEqual(VacationRules.state(VacationSettings(start: day("2026-12-10"), end: day("2026-12-20")), today: today), .active)
        XCTAssertEqual(VacationRules.state(VacationSettings(start: day("2026-12-01"), end: day("2026-12-05")), today: today), .past)
        XCTAssertFalse(VacationRules.isValid(start: day("2026-12-20"), end: day("2026-12-19"), today: today))
        XCTAssertTrue(VacationRules.isValid(start: day("2026-12-23"), end: day("2027-01-03"), today: today))
    }

    @MainActor
    func testModelPersistsAndReloads() async {
        let store = InMemoryDeviceProfileStore()
        let model = DeviceProfileModel(store: store)
        XCTAssertFalse(model.cycle.enabled)
        XCTAssertEqual(model.reminders.enabled, [.water, .meals, .workout, .reports, .friends])
        var reminders = model.reminders
        reminders.set(.friends, on: false)
        reminders.set(.water, on: false)
        model.update(reminders: reminders)
        model.update(cycle: CycleSettings(enabled: true, lastPeriodStart: day("2026-12-09")))
        model.update(vacation: VacationSettings(start: day("2026-12-23"), end: day("2027-01-03")))

        let reloaded = DeviceProfileModel(store: store)
        XCTAssertEqual(reloaded.reminders.enabled, [.meals, .workout, .reports], "un refus des amis est gardé")
        XCTAssertTrue(reloaded.cycle.enabled)
        XCTAssertEqual(reloaded.vacationState(today: day("2026-12-24")), .active)
        reloaded.clearCycle()
        XCTAssertNil(DeviceProfileModel(store: store).cycle.lastPeriodStart)
    }

    @MainActor
    func testMasterSwitchSilencesEverythingAndKeepsChoices() async {
        let store = InMemoryDeviceProfileStore()
        let model = DeviceProfileModel(store: store)
        XCTAssertTrue(model.notificationsOn)
        XCTAssertEqual(model.activeReminders, model.reminders)
        var reminders = model.reminders
        reminders.set(.water, on: false)
        model.update(reminders: reminders)
        model.update(notificationsOn: false)

        let muted = DeviceProfileModel(store: store)
        XCTAssertFalse(muted.notificationsOn)
        XCTAssertTrue(muted.activeReminders.enabled.isEmpty)
        XCTAssertFalse(muted.activeReminders.isOn(.friends))
        XCTAssertEqual(muted.reminders, reminders, "les choix sont gardés")
        muted.update(notificationsOn: true)
        XCTAssertEqual(DeviceProfileModel(store: store).activeReminders, reminders)
    }
}

final class ProfileHistoryImportTests: XCTestCase {
    func testCSVReaderHandlesQuotesNewlinesAndSemicolons() {
        let rows = CSVReader.rows("a;\"b;c\";\"d\"\"e\"\r\n1;\"2\n3\";4\n\n", delimiter: CSVReader.delimiter(of: "a;\"b;c\";\"d\"\"e\""))
        XCTAssertEqual(rows, [["a", "b;c", "d\"e"], ["1", "2\n3", "4"]])
        XCTAssertEqual(CSVReader.normalize("Protéines (g)"), "proteines g")
        XCTAssertEqual(CSVReader.number("1 250,5 kcal"), 1250.5)
    }

    func testMyFitnessPalParsesMealsAndRejectsUnknownFiles() throws {
        let csv = """
        Date,Meal,Food Name,Calories,Fat (g),Saturated Fat,Protein (g),Carbohydrates (g)
        2026-12-01,Breakfast,"Oats, rolled",225,4,1,8,36
        2026-12-01,Dinner,Salmon,410,22,4,40,0
        2026-12-02,Snacks,,120,,,3,
        bad,Lunch,X,1,1,1,1,1
        """
        let parsed = MyFitnessPalCSV.parse(csv)
        XCTAssertNil(parsed.issue)
        XCTAssertEqual(parsed.items.count, 3)
        XCTAssertEqual(parsed.days, 2)
        XCTAssertEqual(parsed.items[0].name, "Oats, rolled")
        XCTAssertEqual(parsed.items[0].mealType, "breakfast")
        XCTAssertEqual(parsed.items[0].fat, 4, "la colonne « Fat » et pas « Saturated Fat »")
        XCTAssertEqual(parsed.items[1].mealType, "dinner")
        XCTAssertEqual(parsed.items[2].name, "Snacks")
        XCTAssertEqual(parsed.items[2].mealType, "snack")
        XCTAssertEqual(MyFitnessPalCSV.parse("Name,Value\nA,1").issue, .unrecognized)
        XCTAssertEqual(MyFitnessPalCSV.parse("").issue, .empty)

        let request = try Endpoints.importMyFitnessPal(parsed.items, idempotencyKey: "k1")
        XCTAssertEqual(request.path, "/nutrition/import")
        XCTAssertEqual(request.idempotencyKey, "k1")
        XCTAssertTrue(String(decoding: request.body ?? Data(), as: UTF8.self).contains(#""mealType":"breakfast""#))
    }

    func testHevyGroupsSetsIntoSessionsAndExercises() throws {
        let csv = """
        title,start_time,end_time,description,exercise_title,superset_id,exercise_notes,set_index,set_type,weight_kg,weight_lbs,reps,distance_km,duration_seconds,rpe
        Push,"22 Dec 2025, 08:00","22 Dec 2025, 09:00",,Bench Press,,,0,warmup,40,,10,,,
        Push,"22 Dec 2025, 08:00","22 Dec 2025, 09:00",,Bench Press,,,1,normal,80,,5,,,8
        Push,"22 Dec 2025, 08:00","22 Dec 2025, 09:00",,Dips,,,0,normal,,,12,,,
        Push,"22 Dec 2025, 08:00","22 Dec 2025, 09:00",,Plank,,,0,normal,,,,,,
        Legs,"24 Dec 2025, 18:30",,,Squat,,,0,normal,,220,5,,,
        Legs,someday,,,Squat,,,0,normal,100,,5,,,
        """
        let parsed = HevyCSV.parse(csv)
        XCTAssertNil(parsed.issue)
        XCTAssertEqual(parsed.sessions.count, 2)
        XCTAssertEqual(parsed.skipped, 1)
        XCTAssertEqual(parsed.setCount, 4, "la série vide de gainage est ignorée")
        let push = parsed.sessions[0]
        XCTAssertEqual(push.date, "2025-12-22")
        XCTAssertEqual(push.startedAt, "2025-12-22T08:00:00.000Z")
        XCTAssertEqual(push.exercises.map(\.name), ["Bench Press", "Dips"])
        XCTAssertEqual(push.exercises[0].sets.map(\.setType), ["warmup", "normal"])
        XCTAssertEqual(push.exercises[0].sets[1].rpe, 8)
        XCTAssertEqual(parsed.sessions[1].exercises[0].sets[0].weightKg, 99.79, accuracy: 0.001)
        XCTAssertTrue(String(decoding: try parsed.payload(), as: UTF8.self).hasPrefix(#"{"sessions":["#))
        XCTAssertEqual(HevyCSV.parse("a,b\n1,2").issue, .unrecognized)
    }

    @MainActor
    func testImportModelReadsThenSendsOnce() async {
        let sender = StubSender()
        sender.respond("POST /workouts/import", json: #"{"ok":true,"imported":1}"#)
        let ctx = context(sender)
        let model = HistoryImportModel()
        model.read(Data("x".utf8), as: .myFitnessPal)
        XCTAssertEqual(model.state, .failed(.empty))
        model.read(Data(), as: .hevy)
        XCTAssertEqual(model.state, .failed(.empty))
        let csv = "title,start_time,exercise_title,reps,weight_kg\nPush,2026-12-01T08:00:00Z,Bench,5,80\n"
        model.read(Data(csv.utf8), as: .hevy)
        XCTAssertEqual(model.state, .ready(.hevy, count: 1, days: 1))
        await model.send(using: ctx.reader)
        XCTAssertEqual(model.state, .done(.hevy, count: 1))
        XCTAssertEqual(sender.requests.filter { $0.path == "/workouts/import" }.count, 1)
    }
}
