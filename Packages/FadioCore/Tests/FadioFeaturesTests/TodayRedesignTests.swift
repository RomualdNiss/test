import XCTest
@testable import FadioFeatures

/// Jeudi 17 décembre 2026, 11 h à Paris.
private let redesignThursday = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
private let redesignParis = TimeZone(identifier: "Europe/Paris")!

private func day(_ text: String) -> DayKey { DayKey(text)! }

private func session(_ id: String, status: String, date: String, kcal: Double? = nil, name: String = "Push") -> WorkoutSession {
    let energy = kcal.map { #","energy":{"activeCalories":\#($0)}"# } ?? ""
    return todayDecode(WorkoutSession.self, #"{"id":"\#(id)","name":"\#(name)","status":"\#(status)","entryDate":"\#(date)"\#(energy)}"#)
}

private let fullDay = """
{"date":"2026-12-17","planLevel":"intermediate",
 "entry":{"date":"2026-12-17","kcalIn":1110,"kcalOut":1520,"balance":-410,"p":125,"steps":5400,"water":1.2,"weight":66.8},
 "energy":{"kcalIn":1110,"tef":111,"kcalOut":1520,"balance":-410,"activeKcal":240},
 "goals":{"kcalIn":2100,"macros":{"proteinGoal":130},"activeKcal":450,"totalOut":2350,"balance":-400,"steps":8000,"hydration":2.5},
 "status":{"kcalIn":{"status":"under","remaining":990},"balance":{"status":"on_target"},
           "steps":{"status":"under","remaining":2600},"hydration":{"status":"under","remaining":1.3}}}
"""

final class TodayRedesignTests: XCTestCase {

    // MARK: Tableau de bord

    func testDefaultLayoutPacksHalfWidgetsInPairs() {
        let rows = DashboardLayout.standard.rows(singleColumn: false)
        XCTAssertEqual(rows.first?.widgets, [.energy])
        XCTAssertTrue(rows.contains(DashboardRow([.water, .steps])))
        XCTAssertTrue(rows.contains(DashboardRow([.weight])), "un demi-widget suivi d'un widget large reste seul")
        XCTAssertEqual(rows.flatMap(\.widgets), DashboardLayout.defaultOrder)
        // En colonne (tailles d'accessibilité) : un widget par ligne.
        let single = DashboardLayout.standard.rows(singleColumn: true)
        XCTAssertEqual(single.count, DashboardLayout.defaultOrder.count)
        XCTAssertTrue(single.allSatisfy { $0.widgets.count == 1 })
    }

    func testRowsCanExcludeWidgets() {
        let layout = DashboardLayout(visible: [.water, .now, .steps])
        XCTAssertEqual(layout.rows(singleColumn: false, excluding: [.now]), [DashboardRow([.water, .steps])])
    }

    func testLayoutEditsKeepAtLeastOneWidgetAndNoDuplicates() {
        var layout = DashboardLayout(visible: [.water, .water, .steps])
        XCTAssertEqual(layout.visible, [.water, .steps])
        XCTAssertTrue(layout.hide(.water))
        XCTAssertFalse(layout.hide(.steps), "le dernier widget reste")
        XCTAssertTrue(layout.show(.energy))
        XCTAssertFalse(layout.show(.energy))
        XCTAssertEqual(layout.visible, [.steps, .energy])
        XCTAssertTrue(layout.move(.energy, by: -1))
        XCTAssertEqual(layout.visible, [.energy, .steps])
        XCTAssertFalse(layout.move(.energy, by: -1))
        XCTAssertFalse(layout.canMove(.energy, by: -1))
        XCTAssertTrue(layout.canMove(.energy, by: 1))
        layout.show(.now)
        XCTAssertTrue(layout.move(.now, to: .energy))
        XCTAssertEqual(layout.visible, [.now, .energy, .steps])
        XCTAssertTrue(layout.hidden.contains(.water))
        XCTAssertFalse(layout.hidden.contains(.now))
    }

    func testUnknownStoredWidgetsAreIgnored() {
        let layout = DashboardLayout(rawValues: ["steps", "futureWidget", "energy"])
        XCTAssertEqual(layout.visible, [.steps, .energy])
    }

    @MainActor
    func testDashboardModelPersistsOnTheDevice() async {
        let store = InMemoryTodayStore()
        let model = DashboardModel(store: store)
        XCTAssertEqual(model.layout, .standard)
        XCTAssertFalse(model.isCustomized)
        model.hide(.friends)
        model.move(.journal, by: -20)
        let reloaded = DashboardModel(store: store)
        XCTAssertTrue(reloaded.isCustomized)
        XCTAssertEqual(reloaded.layout.visible.first, .journal)
        XCTAssertFalse(reloaded.layout.isVisible(.friends))
        reloaded.reset()
        XCTAssertEqual(DashboardModel(store: store).layout, .standard)
    }

    // MARK: Balance énergétique

    func testEnergyBalanceSplitsTheServerTotal() throws {
        let balance = EnergyBalance(summary: todayDecode(DaySummary.self, fullDay))
        XCTAssertEqual(balance.eaten, 1110)
        XCTAssertEqual(balance.goal, 2100)
        XCTAssertEqual(balance.remaining, 990)
        XCTAssertEqual(balance.totalOut, 1520)
        XCTAssertEqual(balance.base, 1169)
        XCTAssertEqual(balance.balance, -410)
        XCTAssertEqual(balance.balanceGoal, -400)
        XCTAssertTrue(balance.balanceOnTarget)
        XCTAssertEqual(balance.eatenPercent, 53)
        let shares = try XCTUnwrap(balance.outShares)
        XCTAssertEqual(shares.base + shares.active + shares.tef, 1, accuracy: 0.0001)
        XCTAssertEqual(shares.active, 240.0 / 1520.0, accuracy: 0.0001)
    }

    func testEnergyBaseIsNeverNegativeAndNeedsATotal() {
        let summary = todayDecode(DaySummary.self, #"{"date":"2026-12-17","energy":{"kcalOut":100,"activeKcal":300,"tef":50}}"#)
        XCTAssertEqual(EnergyBalance(summary: summary).base, 0)
        let empty = todayDecode(DaySummary.self, #"{"date":"2026-12-17"}"#)
        XCTAssertNil(EnergyBalance(summary: empty).base)
        XCTAssertNil(EnergyBalance(summary: empty).outShares)
        XCTAssertFalse(EnergyBalance(summary: empty).hasData)
        XCTAssertEqual(EnergyBalance(summary: empty).eatenProgress, 0)
    }

    /// Une nouvelle journée : 0 pour ce qui se note à la main, « — » pour ce qui se reçoit ; un jour passé reste inconnu.
    func testNewDayStartsAtZeroButAPastDayStaysUnknown() throws {
        let summary = todayDecode(DaySummary.self, #"{"date":"2026-12-17","goals":{"kcalIn":2100,"hydration":2.5,"steps":10000,"macros":{"proteinGoal":150}}}"#)
        let today = EnergyBalance(summary: summary).started(isToday: true)
        XCTAssertEqual(today.eaten, 0)
        XCTAssertEqual(today.remaining, 2100)
        XCTAssertEqual(today.eatenPercent, 0)
        XCTAssertNil(today.balance, "pas de balance inventée")
        let ring = DayEnergy(summary: summary).started(isToday: true)
        XCTAssertEqual(ring.proteinValue, 0)
        XCTAssertEqual(ring.remaining, 2100)
        let goals = DailyGoals.build(summary: summary, isToday: true)
        XCTAssertEqual(goals.first { $0.kind == .eaten }?.value, 0)
        XCTAssertEqual(goals.first { $0.kind == .water }?.value, 0)
        XCTAssertNil(goals.first { $0.kind == .steps }?.value)
        XCTAssertFalse(goals.contains(where: \.isMet))

        XCTAssertNil(EnergyBalance(summary: summary).started(isToday: false).eaten)
        XCTAssertNil(DailyGoals.build(summary: summary).first { $0.kind == .water }?.value)
        // Un repas noté : rien ne change.
        let eaten = EnergyBalance(summary: todayDecode(DaySummary.self, fullDay))
        XCTAssertEqual(eaten.started(isToday: true), eaten)
    }

    func testBalanceHistoryLastSevenDays() {
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-11","balance":-300},{"date":"2026-12-15","balance":-500},{"date":"2026-12-17","balance":-100}]
        """).items
        let days = EnergyHistory.lastDays(entries: entries, endingAt: day("2026-12-17"), todayBalance: -410)
        XCTAssertEqual(days.map(\.day.rawValue).first, "2026-12-11")
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.last?.balance, -410, "la valeur du jour vient de /days")
        XCTAssertEqual(days.last?.isToday, true)
        XCTAssertEqual(EnergyHistory.average(days), -400, "le jour en cours n'entre pas dans la moyenne")
        XCTAssertEqual(EnergyHistory.scale(days, goal: -400), 500)
        XCTAssertEqual(EnergyHistory.scale([], goal: nil), 1)
    }

    func testDailyGoalsFollowTheServerStatus() {
        let summary = todayDecode(DaySummary.self, fullDay)
        let goals = DailyGoals.build(summary: summary, extraWater: 1.3)
        XCTAssertEqual(goals.map(\.kind), [.eaten, .active, .water, .steps, .balance])
        XCTAssertEqual(goals.first { $0.kind == .water }?.isMet, true, "l'eau en attente compte")
        XCTAssertEqual(goals.first { $0.kind == .balance }?.isMet, true)
        XCTAssertEqual(goals.first { $0.kind == .steps }?.isMet, false)
        XCTAssertEqual(goals.first { $0.kind == .steps }?.progress ?? 0, 5400.0 / 8000.0, accuracy: 0.0001)
        let remaining = DailyGoals.remaining(summary: summary, extraWater: 0.3)
        XCTAssertEqual(remaining.waterLiters ?? 0, 1.0, accuracy: 0.0001)
        XCTAssertEqual(remaining.steps, 2600)
        XCTAssertNil(DailyGoals.remaining(summary: summary, extraWater: 2).waterLiters)
    }

    func testEasyPlanHidesActivityAndSteps() {
        let summary = todayDecode(DaySummary.self, fullDay.replacingOccurrences(of: "intermediate", with: "easy"))
        XCTAssertEqual(DailyGoals.build(summary: summary).map(\.kind), [.eaten, .water, .balance])
        XCTAssertNil(DailyGoals.remaining(summary: summary).steps)
    }

    // MARK: Poids

    func testWeightTrendIsALinearFitOverSevenDays() throws {
        let points = [
            WeightPoint(day: day("2026-12-01"), kg: 90), // hors fenêtre
            WeightPoint(day: day("2026-12-11"), kg: 70.6),
            WeightPoint(day: day("2026-12-13"), kg: 70.4),
            WeightPoint(day: day("2026-12-15"), kg: 70.2),
            WeightPoint(day: day("2026-12-17"), kg: 70.0),
        ]
        let trend = try XCTUnwrap(WeightTrend.compute(points: points, endingAt: day("2026-12-17")))
        XCTAssertEqual(trend.pointCount, 4)
        XCTAssertEqual(trend.slopePerDay, -0.1, accuracy: 0.0001)
        XCTAssertEqual(trend.slopePerWeek, -0.7, accuracy: 0.0001)
        XCTAssertEqual(trend.smoothed, 70.0, accuracy: 0.0001)
        XCTAssertEqual(trend.value(on: day("2026-12-27")), 69.0, accuracy: 0.0001)
        XCTAssertEqual(trend.latest.kg, 70.0)

        XCTAssertEqual(WeightProjection.project(trend, target: 68), .eta(day("2027-01-06"), daysAway: 20))
        XCTAssertEqual(WeightProjection.project(trend, target: 70.1), .reached)
        XCTAssertEqual(WeightProjection.project(trend, target: 75), .wrongDirection)
        XCTAssertEqual(WeightProjection.project(trend, target: nil), .noTarget)
        XCTAssertEqual(WeightProjection.project(trend, target: 20), .eta(day("2028-04-30"), daysAway: 500), "moins de deux ans")
        // Une pente lente (−0,07 kg/semaine) : 10 kg demanderaient environ 1 000 jours.
        let slow = try XCTUnwrap(WeightTrend.compute(points: [WeightPoint(day: day("2026-12-11"), kg: 70.06),
                                                              WeightPoint(day: day("2026-12-17"), kg: 70.0)],
                                                     endingAt: day("2026-12-17")))
        XCTAssertEqual(WeightProjection.project(slow, target: 60), .tooSlow, "plus de deux ans")
        XCTAssertEqual(WeightProjection.requiredWeeklyPace(from: trend, target: 68, by: day("2027-01-14")) ?? 0, -0.5, accuracy: 0.0001)
    }

    func testWeightTrendNeedsTwoSpreadPoints() {
        let one = [WeightPoint(day: day("2026-12-17"), kg: 70)]
        XCTAssertNil(WeightTrend.compute(points: one, endingAt: day("2026-12-17")))
        let close = [WeightPoint(day: day("2026-12-16"), kg: 70), WeightPoint(day: day("2026-12-17"), kg: 69.9)]
        XCTAssertNil(WeightTrend.compute(points: close, endingAt: day("2026-12-17")), "deux jours de suite ne font pas une tendance")
        let flat = [WeightPoint(day: day("2026-12-11"), kg: 70), WeightPoint(day: day("2026-12-17"), kg: 70)]
        let trend = WeightTrend.compute(points: flat, endingAt: day("2026-12-17"))
        XCTAssertEqual(trend.map { WeightProjection.project($0, target: 65) }, .tooSlow)
    }

    func testWeightPointsComeFromEntries() {
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-17","weight":70},{"date":"2026-12-15"},{"date":"2026-12-13","weight":70.4}]
        """).items
        XCTAssertEqual(WeightPoint.from(entries: entries).map(\.kg), [70.4, 70])
        XCTAssertEqual(TodayDays.between(day("2026-12-30"), day("2027-01-02")), 3)
        XCTAssertEqual(TodayDays.between(day("2026-12-17"), day("2026-12-10")), -7)
    }

    // MARK: Mascotte

    func testMascotPoseFollowsTheArtDirection() {
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 8)), .hello)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 23)), .rest)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 3)), .rest)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 15, isRestDay: true)), .rest)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 9, isOffline: true)), .offline)
        let planned = NowItem.plannedWorkout(SessionRef(id: "s", name: "Push"))
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 17, now: planned)), .letsGo)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 8, now: planned)), .hello, "le matin, on dit bonjour")
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 9, now: .weeklyInsight(id: "i", periodStart: nil))), .insights)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 15, now: .drinkWater(remainingLiters: 1))), .hydrate)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 20, now: .allDone, goalsComplete: true)), .celebrate)
        XCTAssertNotEqual(TodayMascot.pose(TodayMascotInput(hour: 20, now: .allDone)), .celebrate, "rien d'urgent ne veut pas dire tout fait")
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 14, isEmptyDay: true)), .tip)
        XCTAssertEqual(TodayMascot.pose(TodayMascotInput(hour: 14, now: .weighIn, eatenProgress: 0.8)), .keepGoing)
        XCTAssertEqual(TodayGreeting.at(hour: 7), .morning)
        XCTAssertEqual(TodayGreeting.at(hour: 13), .afternoon)
        XCTAssertEqual(TodayGreeting.at(hour: 19), .evening)
        XCTAssertEqual(TodayGreeting.at(hour: 1), .night)
    }

    // MARK: Résumé du soir

    func testEveningRecapSortsWinsAndMisses() {
        let summary = todayDecode(DaySummary.self, fullDay)
        let recap = EveningRecap.build(summary: summary,
                                       sessions: [session("s1", status: "completed", date: "2026-12-17")],
                                       tomorrowSessions: [session("s2", status: "planned", date: "2026-12-18", name: "Jambes")])
        XCTAssertEqual(recap.wins, [.calories(balance: -410, onTarget: true), .protein(grams: 125, goal: 130),
                                    .workout(name: "Push", done: true)])
        XCTAssertEqual(recap.toCatchUp, [.water(liters: 1.2, goal: 2.5), .steps(5400, goal: 8000)])
        XCTAssertEqual(recap.goalsMet, 3)
        XCTAssertEqual(recap.goalsTotal, 5)
        XCTAssertEqual(recap.tomorrowWorkout?.name, "Jambes")
        XCTAssertEqual(recap.tomorrowKcalGoal, 2100)
        XCTAssertTrue(EveningRecap.isEvening(hour: 21))
        XCTAssertFalse(EveningRecap.isEvening(hour: 18))
    }

    func testEveningRecapMissedWorkoutAndEmptyDay() {
        let recap = EveningRecap.build(summary: nil, sessions: [session("s1", status: "planned", date: "2026-12-17")])
        XCTAssertEqual(recap.toCatchUp, [.workout(name: "Push", done: false)])
        XCTAssertTrue(EveningRecap.build(summary: nil, sessions: []).isEmpty)
    }

    // MARK: Sommeil et performances

    func testSleepPerformanceComparesShortAndLongNights() throws {
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-10","sleepHours":6.0},{"date":"2026-12-11","sleepHours":6.5,"hrv":50,"restingHr":56},
         {"date":"2026-12-13","sleepHours":8.0,"hrv":60,"restingHr":54},{"date":"2026-12-15","sleepHours":7.5},
         {"date":"2026-12-17","sleepHours":7.0}]
        """).items
        let sessions = [
            session("a", status: "completed", date: "2026-12-10", kcal: 400),
            session("b", status: "completed", date: "2026-12-11", kcal: 400),
            session("c", status: "completed", date: "2026-12-13", kcal: 600),
            session("d", status: "completed", date: "2026-12-15", kcal: 600),
            session("e", status: "planned", date: "2026-12-17", kcal: 900),
        ]
        let result = SleepPerformance.build(entries: entries, sessions: sessions, endingAt: day("2026-12-17"))
        XCTAssertEqual(result.comparedSessions, 4)
        XCTAssertTrue(result.canCompare)
        XCTAssertEqual(try XCTUnwrap(result.shortNightDelta), -0.2, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(result.longNightDelta), 0.2, accuracy: 0.0001)
        // Semaine du 11 au 17 : 6,5 + 8 + 7,5 + 7.
        XCTAssertEqual(try XCTUnwrap(result.averageSleep), 7.25, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(result.sleepDebt), 1.5, accuracy: 0.0001)
        XCTAssertEqual(result.averageHRV, 55)
        XCTAssertEqual(result.averageRestingHR, 55)
    }

    func testSleepPerformanceNeedsEnoughSessions() {
        let entries = todayDecode(LenientList<DayEntry>.self, #"[{"date":"2026-12-17","sleepHours":6}]"#).items
        let result = SleepPerformance.build(entries: entries, sessions: [session("a", status: "completed", date: "2026-12-17", kcal: 300)],
                                            endingAt: day("2026-12-17"))
        XCTAssertFalse(result.canCompare)
        XCTAssertEqual(result.comparedSessions, 1)
    }

    func testStreaksAreOrderedByCurrentLength() {
        let summary = todayDecode(GamificationSummary.self, """
        {"streaks":[{"key":"workouts","current":3},{"key":"logging","current":12,"best":21},{"key":"","current":40}]}
        """)
        XCTAssertEqual(TodayStreaks.ordered(summary.streaks).map(\.key), ["logging", "workouts"])
    }

    // MARK: Recherche

    func testSearchMatcherRanksPrefixesFirstAndIgnoresAccents() {
        XCTAssertEqual(SearchMatcher.score("Squat bulgare", query: "squat"), 3)
        XCTAssertEqual(SearchMatcher.score("Front squat", query: "squ"), 2)
        XCTAssertEqual(SearchMatcher.score("Développé couché", query: "DEVELOPPE couche"), 3)
        XCTAssertEqual(SearchMatcher.score("Presse", query: "ress"), 1)
        XCTAssertNil(SearchMatcher.score("Presse", query: "squat"))
        XCTAssertNil(SearchMatcher.score("Presse", query: "  "))
        let ranked = SearchMatcher.rank(["Front squat", "Squat", "Presse", "Squat bulgare"], query: "squat") { $0 }
        XCTAssertEqual(ranked, ["Squat", "Squat bulgare", "Front squat"])
        XCTAssertEqual(SearchMatcher.rank(["a b", "a c", "a d"], query: "a", limit: 2) { $0 }.count, 2)
    }

    // MARK: Démo

    @MainActor
    func testDemoFeedsEveryRedesignedWidget() async throws {
        let ctx = DemoServer.context(now: redesignThursday, timeZone: redesignParis)
        let today = TodayModel(context: ctx, memory: TodayMemory(store: InMemoryTodayStore()))
        await today.load()
        let summary = try XCTUnwrap(today.summary.value)
        let energy = EnergyBalance(summary: summary)
        XCTAssertEqual(energy.base, 1169)
        XCTAssertEqual(summary.entry?.hrv, 62)
        XCTAssertEqual(summary.entry?.restingHr, 54)
        XCTAssertEqual(DailyGoals.build(summary: summary).count, 5)

        let history = TodayHistoryModel(context: ctx)
        await history.load()
        XCTAssertNil(history.entries.error)
        XCTAssertGreaterThanOrEqual(history.entries.value?.count ?? 0, TodayHistoryModel.days)
        let trend = try XCTUnwrap(history.weightTrend())
        XCTAssertLessThan(trend.slopePerWeek, 0, "le poids de Camille baisse")
        if case .eta = WeightProjection.project(trend, target: 63) {} else {
            XCTFail("projection attendue vers 63 kg : \(WeightProjection.project(trend, target: 63))")
        }
        XCTAssertEqual(history.balanceDays(todayBalance: energy.balance).last?.balance, -410)
        XCTAssertFalse(history.completedSessions.isEmpty)
        XCTAssertTrue(history.sleepPerformance.canCompare)
        XCTAssertEqual(history.streaks.first?.key, "logging")

        let search = GlobalSearchModel(context: ctx)
        await search.load()
        search.query = "squat"
        XCTAssertFalse(search.exerciseHits.isEmpty)
        search.query = "push"
        XCTAssertFalse(search.sessionHits.isEmpty)
    }

    // MARK: Feuilles restylées (eau, récupération)

    func testWaterProgressFillsTheGlassAndStopsAtTheGoal() {
        let half = WaterProgress(liters: 1.25, goal: 2.5)
        XCTAssertEqual(half.fraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(half.percent, 50)
        XCTAssertFalse(half.reached)
        XCTAssertEqual(half.remaining ?? 0, 1.25, accuracy: 0.0001)

        let over = WaterProgress(liters: 3, goal: 2.5)
        XCTAssertEqual(over.fraction, 1, "le verre ne déborde pas")
        XCTAssertEqual(over.percent, 120)
        XCTAssertTrue(over.reached)
        XCTAssertNil(over.remaining)

        let noGoal = WaterProgress(liters: 1, goal: nil)
        XCTAssertEqual(noGoal.fraction, 0)
        XCTAssertNil(noGoal.percent)
        XCTAssertFalse(noGoal.reached)
        XCTAssertNil(WaterProgress(liters: 1, goal: 0).goal, "un objectif nul ne compte pas")
    }

    func testWaterAmountStepsAndPreview() {
        XCTAssertEqual(WaterVessel.allCases.map(\.milliliters), [150, 250, 500, 1000])
        XCTAssertEqual(WaterPresets.stepped(milliliters: 250, up: true), 300)
        XCTAssertEqual(WaterPresets.stepped(milliliters: 330, up: true), 350)
        XCTAssertEqual(WaterPresets.stepped(milliliters: 330, up: false), 300)
        XCTAssertEqual(WaterPresets.stepped(milliliters: 50, up: false), 50)
        XCTAssertEqual(WaterPresets.stepped(milliliters: 5000, up: true), 5000)
        XCTAssertEqual(WaterPresets.steppedGoal(liters: 2.5, up: true), 2.75)
        XCTAssertEqual(WaterPresets.steppedGoal(liters: 2.3, up: false), 2.25)
        XCTAssertEqual(WaterPresets.steppedGoal(liters: 0.5, up: false), 0.5)
        XCTAssertEqual(WaterPresets.steppedGoal(liters: 10, up: true), 10)
        XCTAssertEqual(WaterProgress(liters: 1, goal: 2).fraction(adding: 0.5), 0.75, accuracy: 0.0001)
        XCTAssertEqual(WaterProgress(liters: 1.9, goal: 2).fraction(adding: 0.5), 1)
        XCTAssertEqual(WaterProgress(liters: 1, goal: nil).fraction(adding: 0.5), 0)
    }

    func testRecoveryReadinessUsesOnlyWhatWasNoted() {
        XCTAssertNil(RecoveryReadiness.score(RecoveryValues()))
        XCTAssertNil(RecoveryReadiness.score(RecoveryValues(restingHr: 55, hrv: 60)), "FC et VFC seules ne suffisent pas")

        let rested = RecoveryValues(sleepHours: 8, sleepQuality: 5, soreness: 1, mood: 5)
        XCTAssertEqual(RecoveryReadiness.points(rested), 100)
        XCTAssertEqual(RecoveryReadiness.level(rested), .good)

        let tired = RecoveryValues(sleepHours: 4, sleepQuality: 1, soreness: 5, mood: 2)
        // (0,5 + 0 + 0 + 0,25) / 4 = 0,1875
        XCTAssertEqual(RecoveryReadiness.score(tired) ?? -1, 0.1875, accuracy: 0.0001)
        XCTAssertEqual(RecoveryReadiness.level(tired), .low)

        let middle = RecoveryValues(sleepHours: 6, sleepQuality: 3)
        // (0,75 + 0,5) / 2 = 0,625
        XCTAssertEqual(RecoveryReadiness.points(middle), 63)
        XCTAssertEqual(RecoveryReadiness.level(middle), .fair)

        XCTAssertEqual(RecoveryReadiness.score(RecoveryValues(sleepHours: 11)), 1, "plus de 8 h ne dépasse pas le plein")
    }
}
