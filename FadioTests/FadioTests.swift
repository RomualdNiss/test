import XCTest
import UIKit
@testable import Fadio

/// Tests hébergés dans l'app : ils vérifient ce que seul le build iOS produit.
final class FadioTests: XCTestCase {
    func testAppShipsFrenchAndEnglish() {
        let localizations = Bundle.main.localizations
        XCTAssertTrue(localizations.contains("fr"), "\(localizations)")
        XCTAssertTrue(localizations.contains("en"), "\(localizations)")
    }

    func testStringCatalogIsCompiledForBothLanguages() throws {
        func string(_ key: String, _ language: String) throws -> String {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            return bundle.localizedString(forKey: key, value: "MISSING", table: nil)
        }
        XCTAssertEqual(try string("root.title", "fr"), "Salut, moi c'est FADIO.")
        XCTAssertEqual(try string("root.title", "en"), "Hi, I'm FADIO.")
    }

    func testBrandColorsExistInLightAndDark() throws {
        for name in ["AccentColor", "Sky", "Coral", "Success", "Background", "Surface", "Ink"] {
            let color = try XCTUnwrap(UIColor(named: name), name)
            let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            XCTAssertNotEqual(light, dark, "\(name) doit avoir une variante sombre")
        }
    }

    @MainActor
    func testRootViewBuilds() {
        _ = RootView().body
    }
}
