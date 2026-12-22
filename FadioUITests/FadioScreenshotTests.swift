import XCTest

/// Captures de l'app en mode démo (faux serveur local) : chaque onglet et les écrans clés,
/// en français et en anglais, clair et sombre, et en très grande taille de texte.
/// La CI exporte les captures (artefact « screenshots ») pour les relire sans Mac.
///
/// Petit écran : un test UI ne choisit pas son appareil, c'est la destination de `xcodebuild` qui le fait.
/// La CI lance toute la suite sur l'iPhone principal (`scripts/ci-simulator.sh`), puis rejoue sur le build
/// quelques tests de cette classe sur un petit iPhone (SE, mini ou 16e) : artefact « screenshots-small ».
/// La liste de ces tests est dans `.github/workflows/ci.yml` (étape « Captures petit écran ») : un test
/// renommé ici doit l'être là-bas aussi.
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
    private let frDark = Look(name: "fr-sombre", language: "fr", locale: "fr_FR", dark: true)
    private let frLargeText = Look(name: "fr-texte-XL", language: "fr", locale: "fr_FR", dark: false,
                                   textSize: "UICTContentSizeCategoryAccessibilityL")

    /// Le tableau de bord iOS : les alertes d'autorisation (caméra…) lui appartiennent, pas à l'app.
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    /// Ferme une alerte système restée ouverte. Elle survit à `terminate()` et masquerait les captures suivantes.
    /// Rend vrai si une alerte a été fermée.
    @discardableResult
    private func dismissSystemAlert(timeout: TimeInterval) -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return false }
        // Simulateur en anglais ou en français, apostrophe droite ou typographique.
        for label in ["Allow", "OK", "Autoriser", "Don’t Allow", "Don't Allow", "Ne pas autoriser"] {
            let button = alert.buttons[label]
            if button.exists {
                button.tap()
                return true
            }
        }
        // Libellés inattendus : le dernier bouton (l'acceptation sur iOS) plutôt qu'une alerte laissée ouverte.
        let count = alert.buttons.count
        guard count > 0 else { return false }
        alert.buttons.element(boundBy: count - 1).tap()
        return true
    }

    private func launch(_ look: Look, link: String? = nil) -> XCUIApplication {
        // Une alerte d'une capture précédente encore ouverte : fermée avant de lancer.
        dismissSystemAlert(timeout: 0)
        let app = XCUIApplication()
        var arguments = ["-FadioDemo", "-AppleLanguages", "(\(look.language))", "-AppleLocale", look.locale]
        if look.dark { arguments.append("-FadioDemoDark") }
        // Réglages › Apparence lit ce choix (`@AppStorage("appearance")`) : passé par le domaine d'arguments
        // pour que la section coche le thème forcé de la capture (« Sombre » en sombre), sans rien écrire.
        arguments += ["-appearance", look.dark ? "dark" : "light"]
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

    /// Un élément par son identifiant d'accessibilité, quel que soit son type (bouton, liste, défilement…).
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Fait défiler vers le haut jusqu'à ce que l'élément soit à l'écran (les listes chargent leurs lignes au fil
    /// du défilement : on ne teste pas seulement l'existence). Rend vrai s'il est atteignable.
    @discardableResult
    private func scrollTo(_ target: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) -> Bool {
        var swipes = 0
        while !(target.exists && target.isHittable) && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
        return target.exists && target.isHittable
    }

    /// Chaque onglet est ouvert par son lien : la barre se réduit au défilement, ses boutons changent alors de place.
    private func captureTabs(_ look: Look, prefix: String) {
        let tabs: [(String, String)] = [
            ("1-aujourdhui", "fadiotest://today"),
            ("2-entrainement", "fadiotest://training"),
            ("3-nutrition", "fadiotest://nutrition"),
            ("4-social", "fadiotest://social"),
        ]
        for (name, link) in tabs {
            let app = launch(look, link: link)
            XCTAssertGreaterThanOrEqual(app.tabBars.firstMatch.buttons.count, 4, "quatre onglets attendus")
            capture("\(prefix)-\(look.name)-\(name)")
            app.swipeUp()
            capture("\(prefix)-\(look.name)-\(name)-suite")
            app.terminate()
        }
    }

    func testTabsFrenchLight() { captureTabs(frLight, prefix: "a") }

    func testTabsEnglishDark() { captureTabs(enDark, prefix: "b") }

    /// L'onglet Entraînement en sombre, en français (la série « b » le montre en anglais).
    func testTrainingFrenchDark() {
        let app = launch(frDark, link: "fadiotest://training")
        capture("b2-\(frDark.name)-2-entrainement")
        app.swipeUp()
        capture("b2-\(frDark.name)-2-entrainement-suite")
        app.terminate()
    }

    /// La feuille Eau en sombre : choisir la gourde, ajouter, le verre monte.
    func testWaterFrenchDark() {
        let app = launch(frDark, link: "fadiotest://log/water")
        capture("e2-\(frDark.name)-eau")
        let add = element(app, "water.add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "le bouton d'ajout d'eau n'apparaît pas")
        XCTAssertTrue(scrollTo(add, in: app, maxSwipes: 2), "le bouton d'ajout d'eau n'est pas atteignable")
        add.tap()
        capture("e2-\(frDark.name)-eau-apres-ajout")
        app.terminate()
    }

    /// Profil → Connexions : l'appui sur la ligne doit ouvrir l'écran Connexions.
    /// Régression : la navigation ne se faisait pas (le profil restait affiché).
    func testProfileOpensConnections() {
        let app = launch(frLight)
        let avatar = element(app, "today.profile")
        XCTAssertTrue(avatar.waitForExistence(timeout: 10), "l'avatar du profil n'apparaît pas sur Aujourd'hui")
        avatar.tap()

        let row = element(app, "you.profile.connections")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "la ligne Connexions n'apparaît pas dans le profil")
        XCTAssertTrue(scrollTo(row, in: app), "la ligne Connexions n'est pas atteignable dans le profil")
        // Loin de la barre d'onglets et de son accessoire, qui recouvrent le bas de l'écran.
        if row.frame.maxY > app.frame.height * 0.7 { app.swipeUp() }
        row.tap()

        let screen = element(app, "you.connections.screen")
        XCTAssertTrue(screen.waitForExistence(timeout: 10), "l'écran Connexions ne s'ouvre pas depuis le profil")
        XCTAssertFalse(row.exists && row.isHittable, "le profil est resté affiché")
        capture("zi-profil-connexions-\(frLight.name)")
        // Le bas de l'écran (Sauvegarde, Mes données) doit remonter au-dessus de la barre flottante.
        app.swipeUp()
        app.swipeUp()
        capture("zi-profil-connexions-\(frLight.name)-suite")
        app.terminate()
    }

    /// Réglages › Apparence (les trois vignettes), en clair et en sombre.
    func testSettingsAppearance() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://settings")
            let section = element(app, "settings.appearance")
            XCTAssertTrue(scrollTo(section, in: app, maxSwipes: 4), "la section Apparence n'apparaît pas dans les réglages")
            capture("zj-reglages-apparence-\(look.name)")
            app.terminate()
        }
    }

    /// Le panneau d'actions, à part de `testKeyScreens` pour que la CI puisse le rejouer seul sur petit écran.
    func testActionsPanel() {
        let app = launch(frLight, link: "fadiotest://screen/actions")
        capture("zb-actions-\(frLight.name)")
        app.terminate()
    }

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
            ("n-energie", "fadiotest://screen/energy"),
            ("o-projection-poids", "fadiotest://screen/weight-projection"),
            ("p-soiree", "fadiotest://screen/evening"),
            ("q-exercices", "fadiotest://screen/exercises"),
            ("r-progression", "fadiotest://screen/progression"),
            ("s-charge", "fadiotest://screen/training-load"),
            ("t-express", "fadiotest://screen/express"),
            ("u-recettes", "fadiotest://screen/recipes"),
            ("v-mes-aliments", "fadiotest://screen/my-foods"),
            ("w-jeune", "fadiotest://screen/fasting"),
            ("x-courses", "fadiotest://screen/shopping-list"),
            ("y-defis", "fadiotest://screen/challenges"),
            ("z-classement", "fadiotest://screen/leaderboard"),
            ("za-confidentialite", "fadiotest://screen/privacy"),
            ("zd-poids", "fadiotest://log/weight"),
            ("ze-recuperation", "fadiotest://log/recovery"),
            ("zg-connexions", "fadiotest://screen/connections"),
            ("zh-integrations", "fadiotest://screen/integrations"),
        ]
        for (name, link) in screens {
            let app = launch(frLight, link: link)
            capture("\(name)-\(frLight.name)")
            app.terminate()
        }
        captureCamera()
    }

    /// La caméra en dernier : elle ouvre l'alerte d'autorisation du système, qui masquerait les écrans suivants.
    /// L'alerte est capturée (texte d'usage à relire), fermée, puis l'écran caméra est capturé sans elle.
    private func captureCamera() {
        let app = launch(frLight, link: "fadiotest://camera")
        capture("zf-camera-\(frLight.name)")
        if dismissSystemAlert(timeout: 5) {
            capture("zf-camera-\(frLight.name)-apres-alerte")
        }
        app.terminate()
        // Filet : une alerte réapparue pendant la fermeture ne doit pas gêner les tests suivants.
        dismissSystemAlert(timeout: 1)
    }
}
