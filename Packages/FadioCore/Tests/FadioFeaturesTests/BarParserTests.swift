import XCTest
@testable import FadioFeatures

final class BarParserTests: XCTestCase {
    private let programs = [
        BarProgramDay(routineId: "r1", dayId: "d1", name: "Push", routineName: "PPL"),
        BarProgramDay(routineId: "r1", dayId: "d2", name: "Pull", routineName: "PPL"),
        BarProgramDay(routineId: "r1", dayId: "d3", name: "Jambes", routineName: "PPL"),
        BarProgramDay(routineId: "r2", dayId: "d9", name: "Full body", routineName: "Débutant"),
    ]

    private func parse(_ text: String) -> BarIntent { BarParser.parse(text, programs: programs) }

    func testEmpty() {
        XCTAssertEqual(parse(""), .empty)
        XCTAssertEqual(parse("   "), .empty)
    }

    func testWaterWithUnits() {
        XCTAssertEqual(parse("250 ml"), .water(liters: 0.25))
        XCTAssertEqual(parse("250ml"), .water(liters: 0.25))
        XCTAssertEqual(parse("1,5 l"), .water(liters: 1.5))
        XCTAssertEqual(parse("1.5L"), .water(liters: 1.5))
        XCTAssertEqual(parse("33 cl"), .water(liters: 0.33))
        XCTAssertEqual(parse("2 litres"), .water(liters: 2))
        XCTAssertEqual(parse("500 ml d'eau"), .water(liters: 0.5))
        XCTAssertEqual(parse("j'ai bu 750 ml"), .water(liters: 0.75))
        XCTAssertEqual(parse("drank 300 ml of water"), .water(liters: 0.3))
    }

    func testWaterKeywords() {
        XCTAssertEqual(parse("eau 500"), .water(liters: 0.5))
        XCTAssertEqual(parse("Eau 1,5"), .water(liters: 1.5))
        XCTAssertEqual(parse("eau"), .water(liters: 0.25))
        XCTAssertEqual(parse("water 400"), .water(liters: 0.4))
        XCTAssertEqual(parse("+1 verre"), .water(liters: 0.25))
        XCTAssertEqual(parse("2 verres"), .water(liters: 0.5))
        XCTAssertEqual(parse("verre d'eau"), .water(liters: 0.25))
        XCTAssertEqual(parse("1 glass"), .water(liters: 0.25))
        XCTAssertEqual(parse("une bouteille"), .water(liters: 0.5))
        XCTAssertEqual(parse("2 bottles"), .water(liters: 1))
    }

    func testImplausibleWaterIsNotWater() {
        XCTAssertNotEqual(parse("12 l"), .water(liters: 12))
        XCTAssertEqual(parse("verre de vin"), .food(query: "verre de vin"))
    }

    func testWeight() {
        XCTAssertEqual(parse("82,4 kg"), .weight(kg: 82.4))
        XCTAssertEqual(parse("82.4kg"), .weight(kg: 82.4))
        XCTAssertEqual(parse("poids 82.4"), .weight(kg: 82.4))
        XCTAssertEqual(parse("Poids : 80"), .weight(kg: 80))
        XCTAssertEqual(parse("weight 75,25"), .weight(kg: 75.25))
        XCTAssertEqual(parse("pesée 71"), .weight(kg: 71))
        XCTAssertEqual(parse("70 kilos"), .weight(kg: 70))
    }

    func testImplausibleWeightFallsBackToFood() {
        XCTAssertEqual(parse("poids 5"), .food(query: "poids 5"))
        XCTAssertEqual(parse("900 kg"), .food(query: "900 kg"))
    }

    func testSteps() {
        XCTAssertEqual(parse("8000 pas"), .steps(8000))
        XCTAssertEqual(parse("pas 8000"), .steps(8000))
        XCTAssertEqual(parse("12000 steps"), .steps(12000))
        XCTAssertEqual(parse("10 000 pas"), .steps(10000))
        XCTAssertEqual(parse("8000"), .steps(8000))
    }

    func testWorkoutKeywords() {
        XCTAssertEqual(parse("séance"), .startWorkout)
        XCTAssertEqual(parse("Seance"), .startWorkout)
        XCTAssertEqual(parse("workout"), .startWorkout)
        XCTAssertEqual(parse("lancer la séance"), .startWorkout)
        XCTAssertEqual(parse("entraînement"), .startWorkout)
    }

    func testProgramNames() {
        XCTAssertEqual(parse("push"), .startProgramDay(programs[0]))
        XCTAssertEqual(parse("Push"), .startProgramDay(programs[0]))
        XCTAssertEqual(parse("séance jambes"), .startProgramDay(programs[2]))
        XCTAssertEqual(parse("PPL pull"), .startProgramDay(programs[1]))
        XCTAssertEqual(parse("full body"), .startProgramDay(programs[3]))
        // Un programme d'un seul jour se lance par son nom.
        XCTAssertEqual(parse("débutant"), .startProgramDay(programs[3]))
        // Plusieurs jours : le nom du programme seul ne suffit pas.
        XCTAssertEqual(parse("ppl"), .food(query: "ppl"))
    }

    func testUnknownProgramIsFood() {
        XCTAssertEqual(BarParser.parse("push"), .food(query: "push"))
    }

    func testAmbiguousNumbers() {
        XCTAssertEqual(parse("500"), .choose(number: 500, options: [.water(liters: 0.5), .steps(500)]))
        XCTAssertEqual(parse("150"), .choose(number: 150, options: [.weight(kg: 150), .water(liters: 0.15), .steps(150)]))
        XCTAssertEqual(parse("75"), .choose(number: 75, options: [.weight(kg: 75), .water(liters: 0.075)]))
    }

    func testSingleReadingNumbersApplyDirectly() {
        XCTAssertEqual(parse("82,4"), .weight(kg: 82.4))
        XCTAssertEqual(parse("1,5"), .water(liters: 1.5))
        XCTAssertEqual(parse("25000"), .steps(25000))
    }

    func testFood() {
        XCTAssertEqual(parse("café"), .food(query: "café"))
        XCTAssertEqual(parse("2 oeufs et une tartine"), .food(query: "2 oeufs et une tartine"))
        XCTAssertEqual(parse("100 g de riz"), .food(query: "100 g de riz"))
        XCTAssertEqual(parse("  Banane  "), .food(query: "Banane"))
        XCTAssertEqual(parse("pasta with pesto"), .food(query: "pasta with pesto"))
    }

    func testTokenizer() {
        XCTAssertEqual(BarParser.tokenize("82,4kg"), [.number(82.4), .word("kg")])
        XCTAssertEqual(BarParser.tokenize("+1 verre"), [.number(1), .word("verre")])
        XCTAssertEqual(BarParser.tokenize("10 000 pas"), [.number(10000), .word("pas")])
        XCTAssertEqual(BarParser.tokenize("1, 2"), [.number(1), .number(2)])
    }

    func testSuggestionsFollowTheDay() {
        let morning = BarSuggestions.make(BarSuggestionInput(hour: 7))
        XCTAssertEqual(morning.first, .weighIn)
        XCTAssertTrue(morning.contains(.logMeal(slotKey: "breakfast")))

        let lunchDone = BarSuggestions.make(BarSuggestionInput(hour: 12, loggedSlotKeys: ["lunch"], hasWeightToday: true))
        XCTAssertFalse(lunchDone.contains(.logMeal(slotKey: "lunch")))
        XCTAssertFalse(lunchDone.contains(.camera))
        XCTAssertFalse(lunchDone.contains { if case .water = $0 { return true } else { return false } })

        let live = BarSuggestions.make(BarSuggestionInput(hour: 18, hasWeightToday: true,
                                                          plannedSession: SessionRef(id: "p", name: "Push"),
                                                          inProgressSession: SessionRef(id: "s", name: "Push")))
        XCTAssertEqual(live.first, .resume(sessionId: "s", name: "Push"))
        XCTAssertFalse(live.contains(.startPlanned(sessionId: "p", name: "Push")))
        XCTAssertLessThanOrEqual(live.count, 4)

        let night = BarSuggestions.make(BarSuggestionInput(hour: 2, mealSlotKeys: ["breakfast"], hasWeightToday: true))
        XCTAssertEqual(night, [])
    }

    /// Des phrases telles que la dictée les écrit : la même lecture que si on les avait tapées.
    func testDictatedSentences() {
        XCTAssertEqual(BarParser.parse("Je pèse 78,5 kilos"), .weight(kg: 78.5))
        XCTAssertEqual(BarParser.parse("Ce matin je pèse 81 kg"), .weight(kg: 81))
        XCTAssertEqual(BarParser.parse("J'ai bu 500 millilitres d'eau"), .water(liters: 0.5))
        XCTAssertEqual(BarParser.parse("J'ai bu un litre d'eau"), .water(liters: 1))
        XCTAssertEqual(BarParser.parse("un litre et demi d'eau"), .water(liters: 1.5))
        XCTAssertEqual(BarParser.parse("J'ai bu deux verres d'eau"), .water(liters: 0.5))
        XCTAssertEqual(BarParser.parse("J'ai fait 8 000 pas aujourd'hui"), .steps(8000))
        XCTAssertEqual(BarParser.parse("J'ai marché 12000 pas"), .steps(12000))
        XCTAssertEqual(BarParser.parse("deux œufs et une tartine ce matin"), .food(query: "deux œufs et une tartine ce matin"))
    }

    func testMealTiming() {
        let keys = ["breakfast", "lunch", "dinner", "snack"]
        XCTAssertEqual(MealTiming.slot(forHour: 8, among: keys), "breakfast")
        XCTAssertEqual(MealTiming.slot(forHour: 13, among: keys), "lunch")
        XCTAssertEqual(MealTiming.slot(forHour: 16, among: keys), "snack")
        XCTAssertEqual(MealTiming.slot(forHour: 20, among: keys), "dinner")
        XCTAssertNil(MealTiming.slot(forHour: 20, among: ["breakfast", "lunch"]))
    }
}
