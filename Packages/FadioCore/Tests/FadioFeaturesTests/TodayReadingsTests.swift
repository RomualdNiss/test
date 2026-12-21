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
