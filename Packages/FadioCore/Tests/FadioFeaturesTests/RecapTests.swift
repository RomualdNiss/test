import XCTest
@testable import FadioFeatures

/// « Mes stats » : périodes, agrégats (mêmes valeurs que `recapStats.test.js` de l'app web), chargement, partage.
final class RecapTests: XCTestCase {
    // MARK: Aides

    private func day(_ text: String) -> DayKey { DayKey(text)! }

    private func session(_ day: String, name: String = "Push", status: String = "completed", kcal: Double? = nil, minutes: Double? = nil,
                         volume: Double? = nil, distance: Double? = nil, records: Double? = nil) -> RecapSession {
        var session = RecapSession(name: name, day: DayKey(day), status: status)
        session.calories = kcal
        session.durationMin = minutes
        session.volumeKg = volume
        session.distanceKm = distance
        session.records = records
        return session
    }

    private func entries(_ json: String) throws -> [DayEntry] {
        try JSONCoding.decoder.decode(LenientList<DayEntry>.self, from: Data(json.utf8)).items
    }

    private func recap(_ kind: ShareRecapPeriod, _ key: String, entries json: String = "[]",
                       sessions: [RecapSession] = []) throws -> RecapStats {
        let period = try XCTUnwrap(RecapPeriod(kind, key: key))
        return RecapBuilder.build(period: period, entries: try entries(json), sessions: sessions)
    }

    private func find(_ text: String, in stats: RecapStats) throws -> RecapDay {
        try XCTUnwrap(stats.days.first { $0.day == day(text) })
    }

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    // MARK: Périodes

    func testWeekStartsOnMonday() {
        XCTAssertEqual(RecapPeriod(.week, containing: day("2026-11-01")).key, "2026-10-26")
        XCTAssertEqual(RecapPeriod(.week, containing: day("2026-10-26")).key, "2026-10-26")
        XCTAssertEqual(RecapPeriod(.week, containing: day("2026-12-31")).key, "2026-12-28")
        // Avant le lundi de référence (1er janvier 2024).
        XCTAssertEqual(RecapPeriod(.week, containing: day("2023-12-31")).key, "2023-12-25")
        XCTAssertEqual(RecapPeriod.mondayIndex(of: day("2026-07-01")), 2)
        XCTAssertEqual(RecapPeriod.mondayIndex(of: day("2023-12-31")), 6)
    }

    func testRangesIncludeLeapYears() {
        XCTAssertEqual(RecapPeriod(.month, key: "2026-02")?.end, day("2026-02-28"))
        XCTAssertEqual(RecapPeriod(.month, key: "2024-02")?.end, day("2024-02-29"))
        XCTAssertEqual(RecapPeriod(.month, key: "2026-12")?.end, day("2026-12-31"))
        XCTAssertEqual(RecapPeriod(.year, key: "2026")?.days.count, 365)
        XCTAssertEqual(RecapPeriod(.year, key: "2024")?.days.count, 366)
        XCTAssertEqual(RecapPeriod(.week, key: "2026-10-26")?.end, day("2026-11-01"))
    }

    func testDaysAreContiguousAcrossClockChanges() throws {
        // Mars et octobre : changements d'heure en Europe.
        for key in ["2026-03", "2026-10"] {
            let days = try XCTUnwrap(RecapPeriod(.month, key: key)).days
            XCTAssertEqual(days.count, 31)
            XCTAssertEqual(Set(days).count, 31)
            XCTAssertEqual(days.map(\.day), Array(1...31))
        }
    }

    func testShiftCrossesYears() {
        XCTAssertEqual(RecapPeriod(.month, key: "2026-01")?.shifted(by: -1).key, "2025-12")
        XCTAssertEqual(RecapPeriod(.month, key: "2026-12")?.shifted(by: 1).key, "2027-01")
        XCTAssertEqual(RecapPeriod(.month, key: "2026-03")?.shifted(by: -15).key, "2024-12")
        XCTAssertEqual(RecapPeriod(.week, key: "2026-12-28")?.shifted(by: 1).key, "2027-01-04")
        XCTAssertEqual(RecapPeriod(.year, key: "2026")?.shifted(by: -1).key, "2025")
    }

    func testInvalidKeysAreRefused() {
        XCTAssertNil(RecapPeriod(.week, key: "2026-10-27"))
        XCTAssertNil(RecapPeriod(.week, key: "2026-02-30"))
        XCTAssertNil(RecapPeriod(.month, key: ""))
        XCTAssertNil(RecapPeriod(.month, key: "2026"))
        XCTAssertNil(RecapPeriod(.year, key: "2026-07"))
    }

    func testNeverGoesBeyondCurrentPeriod() throws {
        let today = day("2026-08-19")
        let month = try XCTUnwrap(RecapPeriod(.month, key: "2026-08"))
        XCTAssertTrue(month.isCurrent(today: today))
        XCTAssertNil(month.next(today: today))
        XCTAssertEqual(month.shifted(by: -1).next(today: today), month)
        XCTAssertFalse(month.isFinished(today: day("2026-08-31")))
        XCTAssertTrue(month.isFinished(today: day("2026-09-01")))
    }

    func testElapsedDays() throws {
        let month = try XCTUnwrap(RecapPeriod(.month, key: "2026-08"))
        XCTAssertEqual(month.elapsedDays(today: day("2026-08-19")), 19)
        XCTAssertEqual(month.elapsedDays(today: day("2026-09-05")), 31)
        XCTAssertEqual(month.elapsedDays(today: day("2026-07-05")), 0)
    }

    func testInitialPeriod() {
        XCTAssertEqual(RecapPeriod.initial(today: day("2026-08-19")).key, "2026-08")
        XCTAssertEqual(RecapPeriod.initial(today: day("2026-09-03")).key, "2026-08")
        XCTAssertEqual(RecapPeriod.initial(today: day("2026-09-04")).key, "2026-09")
        XCTAssertEqual(RecapPeriod.initial(today: day("2027-01-02")).key, "2026-12")
    }

    func testSwitchingKindStaysAtTheSameMoment() throws {
        let today = day("2026-08-19")
        let current = RecapPeriod(.year, containing: today)
        XCTAssertEqual(current.switched(to: .month, today: today).key, "2026-08")
        XCTAssertEqual(current.switched(to: .week, today: today).key, "2026-08-17")
        let past = try XCTUnwrap(RecapPeriod(.year, key: "2025"))
        XCTAssertEqual(past.switched(to: .month, today: today).key, "2025-12")
        XCTAssertEqual(past.switched(to: .month, today: today).switched(to: .year, today: today).key, "2025")
    }

    func testCurrentPeriodFollowsTheUserTimeZone() {
        let now = date("2026-12-31T23:30:00Z")
        let paris = makeContext(api: FakeAPI(), now: now)
        let newYork = makeContext(api: FakeAPI(), now: now, timeZone: TimeZone(identifier: "America/New_York")!)
        XCTAssertEqual(RecapPeriod(.year, containing: paris.today).key, "2027")
        XCTAssertEqual(RecapPeriod(.year, containing: newYork.today).key, "2026")
    }

    // MARK: Fusion du journal et des séances

    func testTwoSessionsOnOneDayAreAdded() throws {
        let stats = try recap(.month, "2026-07", sessions: [
            session("2026-07-02", kcal: 300, minutes: 45, volume: 4_000),
            session("2026-07-02", name: "Course", kcal: 200, minutes: 30, distance: 5),
        ])
        let day = try find("2026-07-02", in: stats)
        XCTAssertEqual(day.sessionCount, 2)
        XCTAssertEqual(day.calories, 500)
        XCTAssertEqual(day.durationMin, 75)
        XCTAssertEqual(day.intensity, .several)
        XCTAssertEqual(stats.totals.volumeKg, 4_000)
        XCTAssertEqual(stats.totals.distanceKm, 5)
        XCTAssertEqual(stats.totals.activeDays, 1)
    }

    func testJournalTakesOverWithoutSession() throws {
        let stats = try recap(.month, "2026-07",
                              entries: #"[{"date":"2026-07-03","session":"Vélo","sessionCals":420,"sessionDurationMin":50}]"#)
        let day = try find("2026-07-03", in: stats)
        XCTAssertEqual(day.sessionCount, 1)
        XCTAssertEqual(day.calories, 420)
        XCTAssertEqual(stats.totals.sessions, 1)
        XCTAssertEqual(stats.totals.durationMin, 50)
    }

    func testSameSessionIsNotCountedTwice() throws {
        let stats = try recap(.month, "2026-07",
                              entries: #"[{"date":"2026-07-04","session":"Push","sessionCals":500,"sessionDurationMin":60}]"#,
                              sessions: [session("2026-07-04", kcal: 500)])
        XCTAssertEqual(stats.totals.sessions, 1)
        XCTAssertEqual(stats.totals.calories, 500)
    }

    func testPlannedAndCancelledAreIgnored() throws {
        let stats = try recap(.month, "2026-07", sessions: [
            session("2026-07-05", status: "planned", kcal: 100), session("2026-07-06", status: "cancelled", kcal: 100),
        ])
        XCTAssertEqual(stats.totals.sessions, 0)
        XCTAssertNil(stats.totals.calories)
        XCTAssertFalse(stats.hasData)
    }

    func testOutsideThePeriodIsIgnored() throws {
        let stats = try recap(.month, "2026-07", entries: #"[{"date":"2026-06-30","steps":12000}]"#,
                              sessions: [session("2026-08-01", kcal: 999)])
        XCTAssertEqual(stats.totals.sessions, 0)
        XCTAssertNil(stats.totals.steps)
    }

    func testExcludedDayKeepsItsSession() throws {
        let stats = try recap(.month, "2026-07",
                              entries: #"[{"date":"2026-07-07","steps":9000,"kcalIn":2500,"excludeFromStats":true}]"#,
                              sessions: [session("2026-07-07", kcal: 250)])
        XCTAssertNil(stats.totals.steps)
        XCTAssertNil(stats.totals.kcalIn)
        XCTAssertEqual(stats.totals.sessions, 1)
        XCTAssertEqual(stats.highlights.loggedDays, 0)
    }

    // MARK: Inconnu n'est pas zéro

    func testMissingDataStaysUnknown() throws {
        let stats = try recap(.week, "2026-10-26", entries: #"[{"date":"2026-10-26","steps":0,"kcalIn":0,"weight":0}]"#)
        XCTAssertNil(stats.totals.steps)
        XCTAssertNil(stats.totals.kcalIn)
        XCTAssertNil(stats.totals.durationMin)
        XCTAssertNil(stats.averages.steps)
        XCTAssertNil(stats.highlights.weight)
        XCTAssertFalse(stats.hasData)
        // Une ligne vide du serveur n'allume pas la case.
        XCTAssertEqual(try find("2026-10-26", in: stats).intensity, RecapIntensity.none)
        XCTAssertNil(RecapCatalog.value(of: .steps, in: stats))
        XCTAssertTrue(RecapCatalog.shareable(stats).isEmpty)
    }

    func testComputedValuesAloneAreNotALoggedDay() throws {
        let stats = try recap(.week, "2026-10-26", entries: #"[{"date":"2026-10-26","kcalOut":2100,"balance":-2100}]"#)
        XCTAssertEqual(try find("2026-10-26", in: stats).intensity, RecapIntensity.none)
        XCTAssertNil(stats.averages.kcalOut)
    }

    // MARK: Faits marquants

    private func july() throws -> RecapStats {
        try recap(.month, "2026-07", entries: #"[{"date":"2026-07-01","weight":80},{"date":"2026-07-28","weight":78.5}]"#, sessions: [
            session("2026-07-01", kcal: 300, minutes: 60),
            session("2026-07-02", name: "Pull", kcal: 700, minutes: 90),
            session("2026-07-03", kcal: 200, minutes: 30),
            session("2026-07-10", kcal: 100, minutes: 20),
        ])
    }

    func testHighlights() throws {
        let highlights = try july().highlights
        XCTAssertEqual(highlights.streak, 3)
        XCTAssertEqual(highlights.bestDay, day("2026-07-02"))
        XCTAssertEqual(highlights.bestDayCalories, 700)
        XCTAssertEqual(highlights.topSessions.first, RecapNamedCount(name: "Push", count: 3))
        XCTAssertEqual(highlights.weight?.start, 80)
        XCTAssertEqual(highlights.weight?.end, 78.5)
        XCTAssertEqual(highlights.weight?.delta, -1.5)
        XCTAssertEqual(highlights.sessionsPerWeek, 0.9)
        XCTAssertEqual(highlights.activeRate, 13)
        XCTAssertEqual(highlights.averageSessionMin, 50)
    }

    func testBestDayTieGoesToTheBiggestVolume() throws {
        let stats = try recap(.month, "2026-07", sessions: [
            session("2026-07-01", kcal: 300, volume: 1_000), session("2026-07-05", kcal: 300, volume: 2_000),
        ])
        XCTAssertEqual(stats.highlights.bestDay, day("2026-07-05"))
        XCTAssertEqual(stats.highlights.streak, 1)
    }

    func testRoundingMatchesTheWeb() {
        XCTAssertEqual(RecapMath.round(2.5), 3)
        // Math.round(-2.5) vaut -2 en JavaScript.
        XCTAssertEqual(RecapMath.round(-2.5), -2)
        XCTAssertEqual(RecapMath.round1(0.25), 0.3)
    }

    // MARK: Grilles

    func testMonthCalendar() throws {
        let stats = try recap(.month, "2026-07")
        let weeks = stats.weeks
        XCTAssertNil(weeks[0][0])
        XCTAssertNil(weeks[0][1])
        XCTAssertEqual(weeks[0][2]?.day, day("2026-07-01"))
        XCTAssertEqual(weeks.joined().compactMap { $0 }.count, 31)
        XCTAssertTrue(weeks.allSatisfy { $0.count == 7 })
        XCTAssertTrue(stats.months.isEmpty)
    }

    func testYearGrid() throws {
        let stats = try recap(.year, "2026", sessions: [session("2026-03-02", kcal: 400), session("2026-03-09", kcal: 100)])
        XCTAssertEqual(stats.months.count, 12)
        XCTAssertTrue(stats.months.allSatisfy { $0.cells.count == 31 })
        XCTAssertEqual(stats.months[1].cells.compactMap { $0 }.count, 28)
        XCTAssertEqual(stats.months[2].month, MonthKey("2026-03"))
        XCTAssertEqual(stats.months[2].totals.sessions, 2)
        XCTAssertEqual(stats.months[2].totals.calories, 500)
        XCTAssertEqual(stats.totals.days, 365)
        XCTAssertEqual(stats.bestMonth, MonthKey("2026-03"))
        XCTAssertTrue(stats.weeks.isEmpty)
    }

    func testIntensity() {
        var value = RecapDay(day: day("2026-07-01"))
        XCTAssertEqual(value.intensity.rawValue, 0)
        value.hasEntry = true
        XCTAssertEqual(value.intensity.rawValue, 1)
        value.sessionCount = 1
        XCTAssertEqual(value.intensity.rawValue, 2)
        value.sessionCount = 4
        XCTAssertEqual(value.intensity.rawValue, 3)
    }

    func testWeek() throws {
        let stats = try recap(.week, "2026-10-26", sessions: [
            session("2026-10-26", kcal: 400, minutes: 60, volume: 6_000, records: 2),
            session("2026-10-29", name: "Pull", kcal: 380, minutes: 55, volume: 5_000, records: 1),
            session("2026-11-02", name: "Legs", volume: 9_000, records: 4),
            session("2026-10-31", name: "Legs", status: "planned", records: 3),
        ])
        XCTAssertEqual(stats.days.count, 7)
        XCTAssertEqual(stats.totals.sessions, 2)
        XCTAssertEqual(stats.totals.volumeKg, 11_000)
        XCTAssertEqual(stats.totals.records, 3)
        XCTAssertEqual(stats.weeks.count, 1)
        XCTAssertEqual(stats.weeks.first?.compactMap { $0?.day }, stats.days.map(\.day))
    }

    // MARK: Moyennes

    func testAveragesCountLoggedDaysOnly() throws {
        let averages = try recap(.week, "2026-10-26", entries: """
        [{"date":"2026-10-26","kcalIn":2000,"kcalOut":2500,"p":120,"water":2,"otherDrink":0.5,"sleepHours":7,"steps":8000},
         {"date":"2026-10-27","kcalIn":3000,"kcalOut":2500,"p":160,"steps":12000},
         {"date":"2026-10-28","kcalOut":2400,"steps":5000},
         {"date":"2026-10-29","kcalIn":9000,"kcalOut":1000,"excludeFromStats":true}]
        """).averages
        XCTAssertEqual(averages.kcalIn, RecapAverage(value: 2_500, days: 2))
        XCTAssertEqual(try XCTUnwrap(averages.kcalOut).value, 7_400 / 3, accuracy: 0.001)
        XCTAssertEqual(averages.balance, RecapAverage(value: 0, days: 2))
        XCTAssertEqual(averages.protein?.value, 140)
        XCTAssertEqual(averages.water, RecapAverage(value: 2.5, days: 1))
        XCTAssertEqual(averages.sleepHours, RecapAverage(value: 7, days: 1))
        XCTAssertNil(averages.carbs)
    }

    // MARK: Décodage

    func testSessionPageReadsServerTotals() throws {
        let json = """
        {"sessions":[
          {"id":7,"name":"Push","entryDate":"2026-07-02","status":"completed","durationSec":null,
           "totals":{"caloriesBurned":310,"durationSec":3600,"durationMin":60,"volumeKg":"5200.5","distanceKm":0,"sets":18,"reps":160,"avgHr":131,"maxHr":170},
           "stats":{"prCount":2}},
          "illisible",
          {"id":"b","entryDate":"2026-07-03T00:00:00.000Z","status":"completed","durationSec":1800,"energy":{"activeCalories":250}}
        ],"hasMore":true,"nextCursor":"suite"}
        """
        let page = try JSONCoding.decoder.decode(RecapSessionPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.nextCursor, "suite")
        XCTAssertEqual(page.sessions.count, 2)
        let first = page.sessions[0]
        XCTAssertEqual(first.id, "7")
        XCTAssertEqual(first.durationMin, 60)
        XCTAssertEqual(first.volumeKg, 5_200.5)
        XCTAssertEqual(first.records, 2)
        XCTAssertEqual(first.maxHeartRate, 170)
        let second = page.sessions[1]
        XCTAssertEqual(second.day, day("2026-07-03"))
        XCTAssertEqual(second.durationMin, 30)
        XCTAssertEqual(second.calories, 250)
        XCTAssertNil(second.volumeKg)
    }

    // MARK: Chargement

    private func page(_ days: [String], next: String? = nil) -> String {
        let list = days.map { #"{"id":"s-\#($0)","name":"Push","entryDate":"\#($0)","status":"completed","totals":{"durationMin":60}}"# }
        let cursor = next.map { "\"\($0)\"" } ?? "null"
        return #"{"sessions":[\#(list.joined(separator: ","))],"hasMore":\#(next != nil),"nextCursor":\#(cursor)}"#
    }

    @MainActor
    func testLoadsEveryPage() async throws {
        let api = FakeAPI()
        api.on(.get, "/entries", .success(#"[{"date":"2026-12-01","steps":8000}]"#))
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-10", "2026-12-08"], next: "p2")))
        // La séance du 8 revient sur la deuxième page : comptée une fois.
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-08", "2026-12-02"])))
        let model = RecapModel(context: makeContext(api: api))
        XCTAssertEqual(model.period.key, "2026-12")
        await model.load()
        let stats = try XCTUnwrap(model.state.value)
        XCTAssertEqual(stats.totals.sessions, 3)
        XCTAssertEqual(stats.totals.durationMin, 180)
        XCTAssertEqual(stats.totals.steps, 8_000)
        XCTAssertNil(model.missing)
        XCTAssertFalse(model.state.isStale)
        let queries = api.requests.filter { $0.path == "/workouts/sessions" }.map(\.query)
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries.first?["from"], "2026-12-01")
        XCTAssertEqual(queries.first?["to"], "2026-12-31")
        XCTAssertEqual(queries.first?["limit"], "100")
        XCTAssertNil(queries.first?["status"])
        XCTAssertEqual(queries.last?["cursor"], "p2")
    }

    @MainActor
    func testRepeatedCursorStops() async {
        let api = FakeAPI()
        api.on(.get, "/entries", .success("[]"))
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-10"], next: "boucle")))
        let model = RecapModel(context: makeContext(api: api))
        await model.load()
        XCTAssertEqual(model.state.value?.totals.sessions, 1)
        XCTAssertEqual(api.requests.filter { $0.path == "/workouts/sessions" }.count, 2)
    }

    @MainActor
    func testMissingPageDropsSessionsAndSaysSo() async throws {
        let api = FakeAPI()
        api.on(.get, "/entries", .success(#"[{"date":"2026-12-01","steps":8000}]"#))
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-10"], next: "p2")))
        api.on(.get, "/workouts/sessions", .failure(APIError(kind: .transport)))
        let model = RecapModel(context: makeContext(api: api))
        await model.load()
        XCTAssertEqual(model.missing, .sessions)
        XCTAssertEqual(try XCTUnwrap(model.state.value).totals.sessions, 0)
        XCTAssertEqual(model.state.value?.totals.steps, 8_000)
    }

    @MainActor
    func testMissingJournalSaysSo() async {
        let api = FakeAPI()
        api.on(.get, "/entries", .failure(APIError(kind: .transport)))
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-10"])))
        let model = RecapModel(context: makeContext(api: api))
        await model.load()
        XCTAssertEqual(model.missing, .journal)
        XCTAssertEqual(model.state.value?.totals.sessions, 1)
    }

    @MainActor
    func testBothFailingIsAnError() async {
        let api = FakeAPI()
        api.on(.get, "/entries", .failure(APIError(kind: .transport)))
        api.on(.get, "/workouts/sessions", .failure(APIError(kind: .transport)))
        let model = RecapModel(context: makeContext(api: api))
        await model.load()
        XCTAssertNil(model.state.value)
        XCTAssertEqual(model.state.error?.kind, .transport)
    }

    @MainActor
    func testOfflineShowsCachedStats() async {
        let api = FakeAPI()
        api.on(.get, "/entries", .success("[]"))
        api.on(.get, "/entries", .failure(APIError(kind: .transport)))
        api.on(.get, "/workouts/sessions", .success(page(["2026-12-10"])))
        api.on(.get, "/workouts/sessions", .failure(APIError(kind: .transport)))
        let model = RecapModel(context: makeContext(api: api))
        await model.load()
        await model.load()
        XCTAssertEqual(model.state.value?.totals.sessions, 1)
        XCTAssertTrue(model.state.isStale)
        XCTAssertNil(model.missing)
    }

    @MainActor
    func testNavigation() async {
        let model = RecapModel(context: makeContext(api: FakeAPI()))
        XCTAssertTrue(model.isCurrent)
        XCTAssertFalse(model.canGoNext)
        model.goNext()
        XCTAssertEqual(model.period.key, "2026-12")
        model.goPrevious()
        XCTAssertEqual(model.period.key, "2026-11")
        XCTAssertTrue(model.canGoNext)
        XCTAssertTrue(model.state.isLoading)
        model.select(.year)
        XCTAssertEqual(model.period.key, "2026")
        model.goPrevious()
        model.goCurrent()
        XCTAssertEqual(model.period.key, "2026")
    }

    /// Répond après avoir laissé l'écran changer de période.
    private final class HookSender: APISending, @unchecked Sendable {
        @MainActor var hook: (@MainActor () -> Void)?

        func send(_ request: APIRequest) async throws -> HTTPResponse {
            await MainActor.run {
                self.hook?()
                self.hook = nil
            }
            let body = request.path == "/entries" ? #"[{"date":"2026-12-02","steps":5000}]"# : #"{"sessions":[],"hasMore":false}"#
            return HTTPResponse(status: 200, body: Data(body.utf8))
        }
    }

    @MainActor
    func testLateAnswerOfAnotherPeriodIsIgnored() async {
        let sender = HookSender()
        let now = date("2026-12-16T12:00:00Z")
        let zone = TimeZone(identifier: "Europe/Paris")!
        let context = FadioContext(reader: CachingReader(sender: sender, cache: MemoryResponseCache(), now: { now }),
                                   writer: RecordingWriter(), now: { now }, timeZone: { zone })
        let model = RecapModel(context: context)
        sender.hook = { model.goPrevious() }
        await model.load()
        XCTAssertEqual(model.period.key, "2026-11")
        XCTAssertNil(model.state.value)
        XCTAssertTrue(model.state.isLoading)
        await model.load()
        XCTAssertEqual(model.state.value?.period.key, "2026-11")
    }

    // MARK: Démo

    @MainActor
    func testDemoFillsWeekMonthAndYear() async throws {
        let context = DemoServer.context(now: date("2026-12-17T12:00:00Z"), timeZone: TimeZone(identifier: "Europe/Paris")!)
        let model = RecapModel(context: context)
        for kind in ShareRecapPeriod.allCases {
            model.select(kind)
            await model.load()
            let stats = try XCTUnwrap(model.state.value)
            XCTAssertEqual(stats.period.kind, kind)
            XCTAssertNil(model.missing)
            XCTAssertGreaterThan(stats.totals.sessions, 0)
            XCTAssertNotNil(stats.totals.volumeKg)
            XCTAssertNotNil(stats.averages.kcalIn)
            XCTAssertNotNil(stats.averages.steps)
            XCTAssertTrue(stats.days.filter { $0.day > context.today }.allSatisfy { $0.intensity == RecapIntensity.none })
            XCTAssertGreaterThanOrEqual(RecapCatalog.shareable(stats).count, 8)
        }
        let year = try XCTUnwrap(model.state.value)
        XCTAssertTrue(year.months.allSatisfy { $0.totals.sessions > 0 })
        XCTAssertNotNil(year.highlights.weight)
    }

    // MARK: Chiffres partageables

    func testCatalogueFollowsThePeriod() throws {
        let stats = try july()
        XCTAssertEqual(RecapCatalog.value(of: .activeDays, in: stats), .ratio(4, of: 31))
        XCTAssertEqual(RecapCatalog.value(of: .favourite, in: stats), .named("Push", times: 3))
        XCTAssertEqual(RecapCatalog.value(of: .weightDelta, in: stats), .weightChange(-1.5))
        XCTAssertNil(RecapCatalog.value(of: .bestMonth, in: stats))
        XCTAssertNil(RecapCatalog.value(of: .volume, in: stats))
        let ids = RecapCatalog.shareable(stats).map(\.id)
        XCTAssertEqual(ids, RecapStatID.allCases.filter { ids.contains($0) })
        let week = try recap(.week, "2026-10-26", sessions: [session("2026-10-26")])
        XCTAssertNil(RecapCatalog.value(of: .sessionsPerWeek, in: week))
        // À l'écran, zéro séance est un fait ; sur une image, on n'en parle pas.
        let empty = try recap(.week, "2026-10-26")
        XCTAssertEqual(RecapCatalog.value(of: .sessions, in: empty), .count(0))
        XCTAssertTrue(RecapCatalog.shareable(empty).isEmpty)
    }

    func testMacroSplit() throws {
        let stats = try recap(.week, "2026-10-26", entries: #"[{"date":"2026-10-26","kcalIn":2000,"p":100,"c":200,"f":50}]"#)
        // 400, 800 et 450 kcal sur 1650.
        XCTAssertEqual(RecapCatalog.value(of: .macroSplit, in: stats), .split(protein: 24, carbs: 48, fat: 27))
    }

    func testWeightIsNeverSharedByDefault() throws {
        XCTAssertFalse(RecapShareOptions().selection.contains { $0.isPrivate })
        let stats = try july()
        let shareable = RecapCatalog.shareable(stats)
        XCTAssertFalse(RecapShareOptions().visible(from: shareable, period: .month).contains { $0.id.isPrivate })
    }

    func testSelectionStopsAtEight() throws {
        let stats = try july()
        let shareable = RecapCatalog.shareable(stats)
        XCTAssertGreaterThan(shareable.count, RecapShareOptions.maximum)
        var options = RecapShareOptions(layout: .numbers, selection: [])
        for stat in shareable { options.toggle(stat.id, in: shareable) }
        XCTAssertEqual(options.selection.count, 8)
        XCTAssertFalse(options.canAdd(to: shareable))
        let first = try XCTUnwrap(shareable.first)
        options.toggle(first.id, in: shareable)
        XCTAssertEqual(options.selection.count, 7)
        XCTAssertEqual(options.visible(from: shareable, period: .month).map(\.id),
                       shareable.map(\.id).filter { options.selection.contains($0) })
    }

    func testCapacity() {
        var options = RecapShareOptions()
        XCTAssertEqual(options.capacity(for: .month), 6)
        options.format = .square
        XCTAssertEqual(options.capacity(for: .month), 3)
        XCTAssertEqual(options.capacity(for: .week), 6)
        options.layout = .numbers
        XCTAssertEqual(options.capacity(for: .year), 8)
    }

    @MainActor
    func testPreferencesForgetPrivateStats() async {
        let store = InMemorySurfacesStore()
        let preferences = RecapSharePreferences(store: store)
        XCTAssertEqual(preferences.options, RecapShareOptions())
        preferences.options = RecapShareOptions(theme: .gold, format: .square, layout: .numbers, selection: [.sessions, .weightDelta])
        let read = RecapSharePreferences(store: store).options
        XCTAssertEqual(read, RecapShareOptions(theme: .gold, format: .square, layout: .numbers, selection: [.sessions]))
        // Le format est celui de toutes les images partagées.
        XCTAssertEqual(ShareImagePreferences(store: store).format, .square)
    }

    func testThemesKeepTheWebNames() {
        XCTAssertEqual(RecapShareTheme.allCases.map(\.rawValue), ["signature", "nuit", "clair", "flamme", "menthe", "or"])
    }
}
