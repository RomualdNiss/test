import XCTest
@testable import FadioFeatures

/// Saisies piégeuses : un aliment avec un nombre, « pas » au sens de « ne… pas », unités collées.
final class BarParserEdgeTests: XCTestCase {
    private func isFood(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        guard case .food = BarParser.parse(text) else {
            return XCTFail("« \(text) » → \(BarParser.parse(text)), attendu un aliment", file: file, line: line)
        }
    }

    func testFoodWithNumbersStaysFood() {
        isFood("2 oeufs")
        isFood("1 pomme")
        isFood("3 tranches de jambon")
        isFood("200 g de riz")
        isFood("pas de sucre dans mon café")
        isFood("yaourt 0%")
        isFood("café")
    }

    func testUnitsAttached() {
        XCTAssertEqual(BarParser.parse("250ml"), .water(liters: 0.25))
        XCTAssertEqual(BarParser.parse("82,4kg"), .weight(kg: 82.4))
        XCTAssertEqual(BarParser.parse("1.5 L"), .water(liters: 1.5))
    }

    func testImplausibleValuesAreNotLogged() {
        // 50 L d'eau ou 5 kg ne sont pas des saisies plausibles : jamais envoyées telles quelles.
        if case .water = BarParser.parse("50 l") { XCTFail("50 L d'eau") }
        if case .weight = BarParser.parse("5 kg") { XCTFail("5 kg de poids corporel") }
    }
}
