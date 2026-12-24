import XCTest
@testable import FadioFeatures

/// Données absentes, anciennes ou en chargement dans les cartes d'Aujourd'hui, et score des objectifs du jour.
final class TodayReadingsTests: XCTestCase {
    private func day(_ text: String) -> DayKey { DayKey(text)! }

    private let goalsDay = """
    {"date":"2026-12-17","planLevel":"intermediate",
     "entry":{"date":"2026-12-17","kcalIn":1110,"kcalOut":1520,"balance":-410,"steps":5400,"water":1.2},
     "energy":{"kcalIn":1110,"tef":111,"kcalOut":1520,"balance":-410,"activeKcal":240},
     "goals":{"kcalIn":2100,"activeKcal":450,"balance":-400,"steps":8000,"hydration":2.5},
     "status":{"kcalIn":{"status":"under","remaining":990},"balance":{"status":"on_target"}}}
    """

    // MARK: Écart en jours

    func testDaysBetweenCrossesMonthsAndYears() {
        XCTAssertEqual(TodayReadings.days(from: day("2026-12-14"), to: day("2026-12-17")), 3)
        XCTAssertEqual(TodayReadings.days(from: day("2026-12-30"), to: day("2027-01-02")), 3)
        XCTAssertEqual(TodayReadings.days(from: day("2026-03-28"), to: day("2026-03-30")), 2, "heure d'été sans effet")
        XCTAssertEqual(TodayReadings.days(from: day("2026-12-17"), to: day("2026-12-17")), 0)
        XCTAssertEqual(TodayReadings.days(from: day("2026-12-17"), to: day("2026-12-15")), -2)
    }

    // MARK: Valeurs comptées (pas)

    func testCountedTreatsZeroAndNilAsMissing() {
        XCTAssertEqual(TodayReadings.counted(nil), .missing)
        XCTAssertEqual(TodayReadings.counted(0), .missing, "la base garde 0 pas par défaut")
        XCTAssertEqual(TodayReadings.counted(5400), .value(5400, ageDays: 0))
        XCTAssertNil(TodayReading.missing.value)
        XCTAssertFalse(TodayReading.value(5400, ageDays: 0).isOld)
    }

    // MARK: Poids

    func testWeightOfTheDayWins() {
        let reading = TodayReadings.weight(dayWeight: 66.8, history: [WeightPoint(day: day("2026-12-14"), kg: 67.2)],
                                           on: day("2026-12-17"), historyLoading: true, historyFailed: false)
        XCTAssertEqual(reading, .value(66.8, ageDays: 0))
    }

    func testWeightFallsBackToTheLatestOlderWeighIn() {
        let points = [WeightPoint(day: day("2026-12-10"), kg: 67.5), WeightPoint(day: day("2026-12-14"), kg: 67.2),
                      WeightPoint(day: day("2026-12-19"), kg: 66.0)]
        let reading = TodayReadings.weight(dayWeight: nil, history: points, on: day("2026-12-17"),
                                           historyLoading: false, historyFailed: false)
        XCTAssertEqual(reading, .value(67.2, ageDays: 3), "la pesée du 19 est après le jour affiché")
        XCTAssertTrue(reading.isOld)
        XCTAssertEqual(reading.ageDays, 3)
    }

    func testWeightNeverShowsZero() {
        let reading = TodayReadings.weight(dayWeight: 0, history: [WeightPoint(day: day("2026-12-16"), kg: 0)],
                                           on: day("2026-12-17"), historyLoading: false, historyFailed: false)
        XCTAssertEqual(reading, .missing)
    }

    func testWeightTooOldIsMissing() {
        let reading = TodayReadings.weight(dayWeight: nil, history: [WeightPoint(day: day("2026-10-01"), kg: 68)],
                                           on: day("2026-12-17"), historyLoading: false, historyFailed: false)
        XCTAssertEqual(reading, .missing)
    }

    func testWeightWithoutHistoryIsLoadingOrFailed() {
        XCTAssertEqual(TodayReadings.weight(dayWeight: nil, history: [], on: day("2026-12-17"),
                                            historyLoading: true, historyFailed: false), .loading)
        XCTAssertEqual(TodayReadings.weight(dayWeight: nil, history: [], on: day("2026-12-17"),
                                            historyLoading: false, historyFailed: true), .failed)
    }

    // MARK: Objectifs du jour

    func testGoalScoreCountsMetGoals() {
        let goals = DailyGoals.build(summary: todayDecode(DaySummary.self, goalsDay))
        let score = DailyGoalScore(goals: goals)
        XCTAssertEqual(score.total, 5)
        XCTAssertEqual(score.met, 1, "seule la balance est dans la cible")
        XCTAssertEqual(score.fraction, 0.2, accuracy: 0.0001)
        XCTAssertFalse(score.isComplete)
        XCTAssertTrue(DailyGoalScore(met: 3, total: 3).isComplete)
        XCTAssertEqual(DailyGoalScore(met: 0, total: 0).fraction, 0)
    }

    /// La journée telle que le serveur la rend : ni statut d'eau, ni statut de pas, balance `achieved`…
    private func serverDay(balance: Double, status: String, goal: Double = -400, water: Double, steps: Double,
                           level: String = "intermediate") -> DaySummary {
        todayDecode(DaySummary.self, """
        {"date":"2026-12-17","planLevel":"\(level)","entry":{"date":"2026-12-17","kcalIn":1800,"steps":\(steps),"water":\(water)},
         "energy":{"kcalIn":1800,"balance":\(balance)},"goals":{"kcalIn":2100,"steps":8000,"hydration":2.5,"balance":\(goal)},
         "status":{"kcalIn":{"status":"under","remaining":300},"balance":{"status":"\(status)","target":\(goal)}}}
        """)
    }

    func testWaterAndStepsLeftComeFromTheGoals() {
        let day = serverDay(balance: -300, status: "achieved", water: 1, steps: 5000)
        XCTAssertEqual(DailyGoals.message(summary: day), .waterAndSteps(liters: 1.5, steps: 3000))
        XCTAssertEqual(DailyGoals.message(summary: day, extraWater: 1.5), .steps(3000))
        XCTAssertEqual(DailyGoals.message(summary: serverDay(balance: 0, status: "adjust", water: 1, steps: 9000)), .water(liters: 1.5))
        XCTAssertEqual(DailyGoals.message(summary: serverDay(balance: 0, status: "adjust", water: 2.5, steps: 9000)), .allDone)
        XCTAssertNil(DailyGoals.message(summary: serverDay(balance: 0, status: "adjust", water: 2.5, steps: 0)),
                     "aucun pas reçu : on ne dit pas « c'est bon »")
        XCTAssertEqual(DailyGoals.message(summary: serverDay(balance: 0, status: "adjust", water: 2.5, steps: 0, level: "easy")), .allDone)
        XCTAssertEqual(RemainingToday(summary: day).steps, 3000)
        XCTAssertEqual(RemainingToday(summary: day).waterLiters ?? 0, 1.5, accuracy: 0.0001)
    }

    func testBalanceReadsAroundZero() throws {
        func goal(_ summary: DaySummary) throws -> DailyGoal {
            try XCTUnwrap(DailyGoals.build(summary: summary).first { $0.kind == .balance })
        }
        let deficit = try goal(serverDay(balance: -380, status: "achieved", water: 0, steps: 0))
        XCTAssertTrue(deficit.isMet, "`achieved` est le mot du serveur")
        XCTAssertLessThan(try XCTUnwrap(deficit.axis?.value), 0)
        XCTAssertLessThan(try XCTUnwrap(deficit.axis?.goal), 0)

        let surplus = try goal(serverDay(balance: 600, status: "opposite", water: 0, steps: 0))
        XCTAssertFalse(surplus.isMet)
        XCTAssertEqual(surplus.progress, 0, "un surplus ne remplit pas un objectif de déficit")
        XCTAssertGreaterThan(try XCTUnwrap(surplus.axis?.value), 0)
        XCTAssertLessThan(try XCTUnwrap(surplus.axis?.goal), 0)

        XCTAssertEqual(try XCTUnwrap(BalanceAxis(balance: -2000, goal: -400).value), -0.8, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(BalanceAxis(balance: 50, goal: 0).value), 0.1, accuracy: 0.0001)
        XCTAssertNil(BalanceAxis(balance: nil, goal: -400).value)
    }

    func testEatingMoreThanPlannedStillCounts() throws {
        func eaten(status: String, balanceGoal: Int) throws -> DailyGoal {
            let json = #"{"date":"2026-12-23","energy":{"kcalIn":4186,"balance":1605},"goals":{"kcalIn":3228,"balance":\#(balanceGoal)},"status":{"kcalIn":{"status":"\#(status)","remaining":-958}}}"#
            return try XCTUnwrap(DailyGoals.build(summary: todayDecode(DaySummary.self, json)).first { $0.kind == .eaten })
        }
        XCTAssertTrue(try eaten(status: "over", balanceGoal: 200).isMet, "prise de poids : dépasser valide")
        XCTAssertTrue(try eaten(status: "over", balanceGoal: 0).isMet)
        XCTAssertFalse(try eaten(status: "over", balanceGoal: -400).isMet, "perte de poids : dépasser ne valide pas")
        XCTAssertTrue(try eaten(status: "on_target", balanceGoal: -400).isMet)
        XCTAssertFalse(try eaten(status: "under", balanceGoal: 200).isMet)
    }

    func testRecoveryPromptGoesAwayOnceLogged() {
        XCTAssertEqual(NowRules.pick(NowInput(hour: 23, isoWeekday: 3, hasWeightToday: true, hasRecovery: false)), .logRecovery)
        XCTAssertEqual(NowRules.pick(NowInput(hour: 23, isoWeekday: 3, hasWeightToday: true, hasRecovery: true)), .allDone)
        func entry(_ fields: String) -> DayEntry { todayDecode(DayEntry.self, #"{"date":"2026-12-17"\#(fields)}"#) }
        XCTAssertFalse(RecoveryValues.isLogged(in: entry(#","sleepHours":7.2,"soreness":0"#)), "le sommeil d'Apple Santé n'est pas un check-in")
        XCTAssertTrue(RecoveryValues.isLogged(in: entry(#","soreness":2"#)))
        XCTAssertTrue(RecoveryValues.isLogged(in: entry(#","restDay":true"#)))
    }

    @MainActor
    func testRecoveryIsRememberedOnTheDevice() async {
        let store = InMemoryTodayStore()
        TodayMemory(store: store).markRecoveryLogged(on: day("2026-12-17"))
        XCTAssertTrue(TodayMemory(store: store).hasLoggedRecovery(on: day("2026-12-17")))
        XCTAssertFalse(TodayMemory(store: store).hasLoggedRecovery(on: day("2026-12-18")))
    }

    func testMissingStepsAndWaterAreNotZero() {
        let json = """
        {"date":"2026-12-17","planLevel":"intermediate","entry":{"date":"2026-12-17","kcalIn":800,"steps":0},
         "goals":{"kcalIn":2100,"steps":8000,"hydration":2.5,"balance":-400}}
        """
        let goals = DailyGoals.build(summary: todayDecode(DaySummary.self, json))
        let steps = goals.first { $0.kind == .steps }
        XCTAssertNil(steps?.value, "0 pas en base = pas de données")
        XCTAssertEqual(steps?.progress, 0)
        XCTAssertNil(goals.first { $0.kind == .water }?.value, "aucune eau notée")
        XCTAssertNil(goals.first { $0.kind == .balance }?.value)
        XCTAssertEqual(goals.first { $0.kind == .balance }?.progress, 0)

        let pending = DailyGoals.build(summary: todayDecode(DaySummary.self, json), extraWater: 0.25)
        XCTAssertEqual(pending.first { $0.kind == .water }?.value ?? 0, 0.25, accuracy: 0.0001, "l'eau en attente compte")
    }
}
