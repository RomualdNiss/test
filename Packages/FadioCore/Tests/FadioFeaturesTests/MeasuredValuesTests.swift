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

    func testWeekAchievementsAndComparison() {
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-08","kcalIn":1800,"steps":6000,"water":2},
         {"date":"2026-12-14","kcalIn":2000,"steps":9000,"water":2.5,"p":140},
         {"date":"2026-12-15","kcalIn":2200,"steps":7000,"water":1.5,"p":90},
         {"date":"2026-12-16","kcalIn":300,"steps":500}]
        """).items
        let sessions = todayDecode(WorkoutSessionPage.self, """
        {"sessions":[{"id":"a","entryDate":"2026-12-14","status":"completed"},{"id":"b","entryDate":"2026-12-16","status":"planned"},
         {"id":"c","entryDate":"2026-12-07","status":"completed"},{"id":"d","entryDate":"2026-12-12","status":"completed"}]}
        """).sessions
        let goals = todayDecode(UserSettings.self, #"{"stepGoal":8000,"hydrationGoal":2.5,"proteinGoal":130}"#)
        let today = DayKey("2026-12-16")!
        let days = WeekBuilder.build(weekStart: DayKey("2026-12-14")!, today: today, entries: entries, sessions: sessions)
        XCTAssertEqual(days[0].achievements(goals: goals), [.workout, .steps, .water, .protein])
        XCTAssertEqual(days[1].achievements(goals: goals), [])
        XCTAssertEqual(days[0].achievements(goals: nil), [.workout], "sans objectif connu, rien n'est dit réussi")
        let easy = todayDecode(UserSettings.self, #"{"stepGoal":8000,"goalPlan":{"level":"easy"}}"#)
        XCTAssertEqual(days[0].achievements(goals: easy), [.workout], "le plan Facile n'a pas d'objectif de pas")

        let before = WeekBuilder.build(weekStart: DayKey("2026-12-07")!, today: today, entries: entries, sessions: sessions)
        let stats = Dictionary(uniqueKeysWithValues: WeekStat.build(days: days, previous: before).map { ($0.kind, $0) })
        XCTAssertEqual(stats[.kcal]?.value, 2100, "la journée en cours ne compte pas")
        XCTAssertEqual(stats[.kcal]?.delta, 300)
        XCTAssertEqual(stats[.steps]?.value, 8000)
        XCTAssertEqual(stats[.water]?.delta, 0)
        XCTAssertEqual(stats[.workouts]?.value, 1)
        XCTAssertEqual(stats[.workouts]?.previous, 1, "au même jour : la séance du samedi d'avant ne compte pas encore")
        let alone = WeekStat.build(days: days, previous: [])
        XCTAssertTrue(alone.allSatisfy { $0.delta == nil })
    }

    func testRecordedPortionIsShownAsEntered() throws {
        func item(_ json: String) -> MealItem { todayDecode(MealItem.self, json) }
        let yogurt = item(#"{"id":1,"name":"Skyr","grams":300,"quantity":2,"quantityUnit":"serving","kcal":190,"foodItem":{"id":4,"name":"Skyr","kcalPer100g":63,"portions":[{"label":"pot","grams":150}]}}"#)
        XCTAssertEqual(yogurt.referenceFood.kcalPer100g, 63)
        let choice = PortionChoice.recorded(yogurt, food: yogurt.referenceFood)
        XCTAssertEqual(choice.unit, .portion(Portion(label: "pot", grams: 150)))
        XCTAssertEqual(choice.quantity, 2)
        XCTAssertEqual(choice.grams, 300)

        let free = item(#"{"id":2,"name":"Tarte","grams":120,"quantity":1,"quantityUnit":"serving","kcal":300,"sugar":24}"#)
        XCTAssertEqual(PortionChoice.recorded(free, food: free.referenceFood).unit, .portion(Portion(label: "portion", grams: 120)))
        XCTAssertEqual(try XCTUnwrap(free.referenceFood.kcalPer100g), 250, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(free.referenceFood.sugarPer100g), 20, accuracy: 0.001)

        let weighed = item(#"{"id":3,"name":"Riz","grams":180,"quantity":180,"quantityUnit":"g"}"#)
        XCTAssertEqual(PortionChoice.recorded(weighed, food: weighed.referenceFood), PortionChoice(unit: .grams, quantity: 180))
        XCTAssertEqual(PortionChoice.recorded(weighed, food: weighed.referenceFood).unitForServer, "g")
        let drink = item(#"{"id":4,"name":"Lait","grams":206,"quantity":200,"quantityUnit":"ml"}"#)
        XCTAssertEqual(PortionChoice.recorded(drink, food: drink.referenceFood), PortionChoice(unit: .grams, quantity: 206))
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
