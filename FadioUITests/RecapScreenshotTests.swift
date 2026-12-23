import XCTest

/// Captures de « Mes stats » (mode démo) : semaine, mois, année et feuille de partage, clair et sombre,
/// et en très grande taille de texte. Même principe que `FadioScreenshotTests`.
final class RecapScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(language: String = "fr", locale: String = "fr_FR", dark: Bool, textSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-FadioDemo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
                         "-appearance", dark ? "dark" : "light", "-FadioDemoLink", "fadiotest://screen/recap"]
        if dark { arguments.append("-FadioDemoDark") }
        if let textSize { arguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.segmentedControls.firstMatch.waitForExistence(timeout: 20), "« Mes stats » n'apparaît pas")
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

    /// 0 = semaine, 1 = mois, 2 = année.
    private func select(_ index: Int, in app: XCUIApplication) {
        app.segmentedControls.firstMatch.buttons.element(boundBy: index).tap()
    }

    /// Le mois, puis sa feuille de partage (aperçu, choix des chiffres).
    private func captureRecap(_ app: XCUIApplication, look: String) {
        select(1, in: app)
        capture("recap-mois-\(look)")
        openShare(app)
        capture("recap-partage-mois-\(look)")
        app.swipeUp()
        capture("recap-partage-choix-\(look)")
        app.terminate()
    }

    private func openShare(_ app: XCUIApplication) {
        let share = app.buttons["recap.share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "le bouton de partage n'apparaît pas")
        share.tap()
    }

    func testRecapLight() {
        captureRecap(launch(dark: false), look: "fr-clair")
    }

    func testRecapDark() {
        captureRecap(launch(language: "en", locale: "en_US", dark: true), look: "en-dark")
    }

    func testRecapYearLight() {
        let app = launch(dark: false)
        select(2, in: app)
        capture("recap-annee-fr-clair")
        openShare(app)
        capture("recap-partage-annee-fr-clair")
        app.terminate()
    }

    func testRecapYearDark() {
        let app = launch(dark: true)
        select(2, in: app)
        capture("recap-annee-fr-sombre")
        app.swipeUp()
        capture("recap-annee-chiffres-fr-sombre")
        app.terminate()
    }

    func testRecapWeek() {
        let app = launch(dark: false)
        select(0, in: app)
        capture("recap-semaine-fr-clair")
        openShare(app)
        capture("recap-partage-semaine-fr-clair")
        app.terminate()
    }

    func testRecapLargeText() {
        captureRecap(launch(dark: false, textSize: "UICTContentSizeCategoryAccessibilityL"), look: "fr-texte-XL")
    }
}
