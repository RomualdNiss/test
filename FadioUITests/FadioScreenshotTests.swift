import XCTest

/// Captures de l'app en mode démo (faux serveur local) : chaque onglet et les écrans clés,
/// en français et en anglais, clair et sombre, et en très grande taille de texte.
/// La CI exporte les captures (artefact « screenshots ») pour les relire sans Mac.
final class FadioScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private struct Look {
        let name: String
        let language: String
        let locale: String
        let dark: Bool
        var textSize: String? = nil
    }

    private let frLight = Look(name: "fr-clair", language: "fr", locale: "fr_FR", dark: false)
    private let enDark = Look(name: "en-dark", language: "en", locale: "en_US", dark: true)
    private let frLargeText = Look(name: "fr-texte-XL", language: "fr", locale: "fr_FR", dark: false,
                                   textSize: "UICTContentSizeCategoryAccessibilityL")

    private func launch(_ look: Look, link: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-FadioDemo", "-AppleLanguages", "(\(look.language))", "-AppleLocale", look.locale]
        if look.dark { arguments.append("-FadioDemoDark") }
        if let size = look.textSize { arguments += ["-UIPreferredContentSizeCategoryName", size] }
        if let link { arguments += ["-FadioDemoLink", link] }
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15), "la barre d'onglets n'apparaît pas")
        return app
    }

    private func capture(_ name: String) {
        // Laisse le temps aux chargements (faux serveur local) et aux animations.
        Thread.sleep(forTimeInterval: 2.5)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func captureTabs(_ look: Look, prefix: String) {
        let app = launch(look)
        let tabs = app.tabBars.firstMatch.buttons
        // Quatre onglets, plus la recherche (rôle `.search`, parfois rendue à part de la barre).
        XCTAssertGreaterThanOrEqual(tabs.count, 4, "quatre onglets attendus")
        let names = ["1-aujourdhui", "2-entrainement", "3-nutrition", "4-social"]
        for (index, name) in names.enumerated() where index < tabs.count {
            tabs.element(boundBy: index).tap()
            capture("\(prefix)-\(look.name)-\(name)")
            if index == 0 {
                // Le bas de la journée (fil, amis).
                app.swipeUp()
                capture("\(prefix)-\(look.name)-\(name)-suite")
            }
        }
        app.terminate()
    }

    func testTabsFrenchLight() { captureTabs(frLight, prefix: "a") }

    func testTabsEnglishDark() { captureTabs(enDark, prefix: "b") }

    func testTodayLargeText() {
        let app = launch(frLargeText)
        capture("c-\(frLargeText.name)-aujourdhui")
        app.swipeUp()
        capture("c-\(frLargeText.name)-aujourdhui-suite")
        app.terminate()
    }

    func testKeyScreens() {
        let screens: [(String, String)] = [
            ("d-repas", "fadiotest://log/meal?slot=lunch"),
            ("e-eau", "fadiotest://log/water"),
            ("f-programmes", "fadiotest://workout/programs"),
            ("g-historique", "fadiotest://workout/history"),
            ("h-amis", "fadiotest://friends"),
            ("i-notifications", "fadiotest://notifications"),
            ("j-bilan", "fadiotest://insight"),
            ("k-reglages", "fadiotest://settings"),
            ("l-qualite", "fadiotest://data-quality"),
            ("m-profil", "fadiotest://profile"),
        ]
        for (name, link) in screens {
            let app = launch(frLight, link: link)
            capture("\(name)-\(frLight.name)")
            app.terminate()
        }
    }
}
