import XCTest
@testable import FadioFeatures

/// Données absentes hors d'Aujourd'hui : la base renvoie 0 pour « rien de mesuré », l'app n'affiche jamais ce 0.
final class MeasuredValuesTests: XCTestCase {
    func testZeroNegativeAndNonFiniteAreAbsent() {
        XCTAssertNil(MeasuredValues.present(nil))
        XCTAssertNil(MeasuredValues.present(0))
        XCTAssertNil(MeasuredValues.present(-1))
        XCTAssertNil(MeasuredValues.present(.nan))
        XCTAssertNil(MeasuredValues.present(.infinity))
        XCTAssertEqual(MeasuredValues.present(72.4), 72.4)
        XCTAssertEqual(MeasuredValues.present(1), 1)
    }

    func testAgeInDaysNeverNegative() {
        let today = DayKey("2026-12-17")!
        XCTAssertEqual(MeasuredValues.ageDays(of: today, today: today), 0)
        XCTAssertEqual(MeasuredValues.ageDays(of: DayKey("2026-12-16")!, today: today), 1)
        XCTAssertEqual(MeasuredValues.ageDays(of: DayKey("2026-12-14")!, today: today), 3)
        // Passage de mois et d'heure d'été sans piège : des jours civils.
        XCTAssertEqual(MeasuredValues.ageDays(of: DayKey("2026-03-28")!, today: DayKey("2026-04-02")!), 5)
        XCTAssertEqual(MeasuredValues.ageDays(of: DayKey("2026-12-18")!, today: today), 0, "une date après aujourd'hui n'a pas d'âge")
    }

    func testWeekDaysDropTheZerosOfTheDatabase() {
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-14","kcalIn":2000,"weight":0,"steps":8000},
         {"date":"2026-12-15","kcalIn":1900,"weight":72.4,"steps":0},
         {"date":"2026-12-16","kcalIn":0,"weight":0,"steps":0}]
        """).items
        let days = WeekBuilder.build(weekStart: DayKey("2026-12-14")!, today: DayKey("2026-12-17")!, entries: entries, sessions: [])
        XCTAssertNil(days[0].weight, "jamais « 0 kg »")
        XCTAssertEqual(days[0].steps, 8000)
        XCTAssertEqual(days[1].weight, 72.4)
        XCTAssertNil(days[1].steps, "jamais « 0 pas »")
        XCTAssertNil(days[2].kcalIn)
        XCTAssertFalse(days[2].hasData, "une journée faite de zéros est une journée vide")
    }

    func testWidgetSnapshotNeverCarriesZeroWeightOrSteps() throws {
        let json = #"{"date":"2026-12-16","entry":{"date":"2026-12-16","kcalIn":900,"steps":0,"weight":0},"goals":{"steps":8000}}"#
        let summary = try JSONCoding.decoder.decode(DaySummary.self, from: Data(json.utf8))
        let snapshot = WidgetSnapshot(summary: summary, fallbackDay: DayKey("2026-12-16")!,
                                      timeZone: TimeZone(identifier: "Europe/Paris")!, now: Date(), hour: 8)
        XCTAssertNil(snapshot.weightKg)
        XCTAssertNil(snapshot.steps)
        XCTAssertEqual(snapshot.stepsFraction, 0, "la jauge reste vide, sans « 0 » écrit")
        XCTAssertEqual(snapshot.nextAction, .weighIn, "pas de pesée ce matin : le widget la propose")
    }

    func testOldSnapshotFileWithZerosIsReadAsAbsent() {
        // Un instantané écrit par une version précédente (avant la normalisation) peut porter des 0.
        var snapshot = WidgetSnapshot(day: DayKey("2026-12-16")!, timeZoneID: "Europe/Paris", generatedAt: Date())
        snapshot.weightKg = 0
        snapshot.steps = 0
        XCTAssertNil(snapshot.measuredWeightKg)
        XCTAssertNil(snapshot.measuredSteps)
        snapshot.weightKg = 71.2
        snapshot.steps = 4200
        XCTAssertEqual(snapshot.measuredWeightKg, 71.2)
        XCTAssertEqual(snapshot.measuredSteps, 4200)
    }
}
