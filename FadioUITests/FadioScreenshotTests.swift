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

    private func launch(_ look: Look, link: String? = nil, onboarding: Bool = false) -> XCUIApplication {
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
        if onboarding { arguments.append("-FadioDemoOnboarding") }
        app.launchArguments = arguments
        app.launch()
        if onboarding {
            XCTAssertTrue(element(app, "onboarding.continue").waitForExistence(timeout: 15), "l'inscription n'apparaît pas")
            return app
        }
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
        // Glissé lent et tenu, sans élan : `swipeUp()` dépassait la cible sur un petit écran.
        // Dans la marge : sur une carte, un Mac lent y voit un appui long et ouvre son menu.
        while !(target.exists && target.isHittable) && swipes < maxSwipes * 2 {
            // Sur un Mac très lent, le glissé dans la marge peut n'avoir aucun effet : un balayage lent prend le relais.
            if swipes >= 4 && swipes % 2 == 1 {
                app.swipeUp(velocity: .slow)
                swipes += 1
                continue
            }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.65))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.3))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.2)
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
        // Un appui pendant le premier chargement se perdait sur les simulateurs chargés : la journée d'abord.
        XCTAssertTrue(app.buttons["Balance énergétique"].firstMatch.waitForExistence(timeout: 20), "la journée ne se charge pas")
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

    /// Le journal en tableau, puis le choix de ses colonnes.
    func testJournalColumns() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://screen/journal")
            let columns = element(app, "you.journal.columnsButton")
            XCTAssertTrue(columns.waitForExistence(timeout: 10), "le bouton Colonnes n'apparaît pas")
            capture("zo-journal-\(look.name)")
            XCTAssertTrue(element(app, "you.journal.exportButton").exists, "le bouton Exporter n'apparaît pas")
            XCTAssertTrue(scrollTo(columns, in: app, maxSwipes: 2), "le bouton Colonnes n'est pas atteignable")
            columns.tap()
            capture("zo-journal-colonnes-\(look.name)")
            app.terminate()
        }
    }

    /// Une séance passée : le superset regroupé, son repos, et la course avec ses propres chiffres.
    func testPastWorkout() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://workout/history")
            // La démo termine « Pull » par une course ; ses deux derniers exercices de musculation s'enchaînent.
            let pull = app.staticTexts["Pull"].firstMatch
            XCTAssertTrue(pull.waitForExistence(timeout: 10), "l'historique ne se charge pas")
            pull.tap()
            let group = element(app, "workout-block-group")
            XCTAssertTrue(scrollTo(group, in: app), "le superset n'est pas regroupé")
            if group.frame.minY > app.frame.height * 0.5 { app.swipeUp() }
            capture("zp-seance-superset-\(look.name)")
            app.swipeUp()
            app.swipeUp()
            // L'app figeait ici : la course du bas doit répondre après le défilement.
            XCTAssertTrue(app.staticTexts["Course à pied"].firstMatch.waitForExistence(timeout: 5), "le bas de la séance ne s'affiche pas")
            capture("zp-seance-course-\(look.name)")
            app.terminate()
        }
    }

    /// Les dessins du FADIO Studio : les vignettes du catalogue, puis les deux poses de la fiche.
    func testExerciseDrawings() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://screen/exercises")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Développé couché")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "le catalogue ne s'affiche pas")
            capture("q2-\(look.name)-catalogue-dessins")
            row.tap()
            XCTAssertTrue(app.staticTexts["Étapes"].firstMatch.waitForExistence(timeout: 10), "la fiche ne s'ouvre pas")
            // Un cycle dure 4 s, une capture toutes les 2,5 s : les trois montrent les deux poses.
            for shot in 1...3 { capture("q3-\(look.name)-fiche-dessin-\(shot)") }
            app.terminate()
        }
    }

    /// Le classement : chaque mesure, et la période quand elle compte.
    func testLeaderboardMetrics() {
        let app = launch(frLight, link: "fadiotest://screen/leaderboard")
        for metric in ["sessions", "steps", "volume", "streak"] {
            let chip = element(app, "social.leaderboard.chip-\(metric)")
            XCTAssertTrue(chip.waitForExistence(timeout: 10), "la mesure \(metric) n'apparaît pas")
            chip.tap()
            capture("zq-classement-\(metric)-\(frLight.name)")
        }
        app.terminate()
    }

    /// Personnaliser l'accueil : « Terminé » reste visible en bas, même après avoir défilé.
    func testCustomizeHome() {
        let app = launch(frLight)
        let edit = element(app, "today.dashboard.edit")
        XCTAssertTrue(app.buttons["Balance énergétique"].firstMatch.waitForExistence(timeout: 20), "la journée ne se charge pas")
        XCTAssertTrue(scrollTo(edit, in: app, maxSwipes: 12), "le bouton Personnaliser n'est pas atteignable")
        // Loin de la barre d'onglets, qui recouvre le bas de l'écran.
        if edit.frame.maxY > app.frame.height * 0.75 { app.swipeUp() }
        edit.tap()
        let done = element(app, "today.dashboard.done")
        XCTAssertTrue(done.waitForExistence(timeout: 5) && done.isHittable, "« Terminé » n'est pas visible")
        capture("zr-accueil-modifier-\(frLight.name)")
        app.swipeUp()
        XCTAssertTrue(done.isHittable, "« Terminé » disparaît en défilant")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "« Terminé » ne ferme pas la personnalisation")
        app.terminate()
    }

    /// Toucher sa photo l'ouvre en grand, avec de quoi la changer.
    func testProfilePhoto() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://profile")
            let photo = element(app, "you.photo")
            XCTAssertTrue(photo.waitForExistence(timeout: 10), "la photo de profil n'apparaît pas")
            photo.tap()
            capture("zs-photo-\(look.name)")
            app.terminate()
        }
    }

    /// Le panneau d'actions, à part de `testKeyScreens` pour que la CI puisse le rejouer seul sur petit écran.
    func testActionsPanel() {
        let app = launch(frLight, link: "fadiotest://screen/actions")
        capture("zb-actions-\(frLight.name)")
        app.terminate()
    }

    /// Un produit scanné : rien n'est ajouté avant d'avoir vu les macros et choisi la quantité.
    /// Le simulateur n'a pas de caméra : le code est tapé au clavier, la suite est la même.
    func testYScannedFood() {
        let app = launch(frLight, link: "fadiotest://camera/barcode")
        dismissSystemAlert(timeout: 5)
        let keyboard = element(app, "camera.typeBarcode")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "la saisie du code-barres n'apparaît pas")
        keyboard.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "l'alerte de saisie n'apparaît pas")
        alert.textFields.firstMatch.typeText("3017620422003")
        alert.buttons.element(boundBy: 1).tap()

        let add = element(app, "nutrition.detail.add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "la fiche du produit ne s'ouvre pas")
        let dose = element(app, "nutrition.quick.2000")
        XCTAssertTrue(dose.waitForExistence(timeout: 5) && dose.isHittable, "la quantité doit être visible sans défiler")
        capture("d2-\(frLight.name)-scan-fiche")
        // `isHittable` reste vrai sous la barre « Ajouter » : sur iPhone SE, l'appui ajoutait l'aliment.
        XCTAssertLessThanOrEqual(dose.frame.maxY, add.frame.minY, "la quantité passe sous le bouton Ajouter")
        dose.tap()
        capture("d3-\(frLight.name)-scan-200g")
        XCTAssertTrue(add.exists, "choisir une quantité ne doit rien ajouter")
        add.tap()
        capture("d4-\(frLight.name)-scan-ajoute")
        app.terminate()
    }

    /// La feuille d'ajout unique : ses six façons d'ajouter, l'ajout en un geste, la description, une fiche à corriger.
    func testYAddSheet() {
        let app = launch(frLight, link: "fadiotest://log/meal?slot=breakfast")
        dismissSystemAlert(timeout: 5)
        let describe = element(app, "nutrition.shortcut.add-describe")
        XCTAssertTrue(describe.waitForExistence(timeout: 10), "les façons d'ajouter n'apparaissent pas")
        capture("d5-\(frLight.name)-ajout-habituels")
        element(app, "nutrition.add.source-favorites").tap()
        capture("d6-\(frLight.name)-ajout-favoris")
        describe.tap()
        let text = element(app, "nutrition.describe.text")
        XCTAssertTrue(text.waitForExistence(timeout: 5), "la description ne s'ouvre pas")
        capture("d7-\(frLight.name)-decrire")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))

        element(app, "nutrition.shortcut.add-food").tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5), "l'éditeur d'aliment ne s'ouvre pas")
        capture("d8-\(frLight.name)-creer-aliment")
        app.terminate()
    }

    /// Une séance en triset, du début au repos : le tour, l'enchaînement, le repos, l'îlot et l'écran verrouillé.
    /// En dernier dans la classe (ordre alphabétique) : il verrouille l'écran du simulateur.
    func testZLiveTriset() {
        let look = frDark
        let app = startPlannedWorkout(look, prefix: "s0")

        let done = element(app, "workout.round.done")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "le tour du triset n'apparaît pas")
        capture("s1-\(look.name)-triset-tour")
        done.tap()
        capture("s2-\(look.name)-triset-deuxieme")

        // Effort, type de série, note et outils sont derrière « Détails ».
        let details = element(app, "workout.details")
        XCTAssertTrue(scrollTo(details, in: app, maxSwipes: 2), "« Détails » n'est pas atteignable")
        details.tap()
        capture("s2b-\(look.name)-triset-details")
        let tool = element(app, "workout.tool.superset")
        if scrollTo(tool, in: app, maxSwipes: 2) {
            tool.tap()
            capture("s3-\(look.name)-triset-choix")
            app.swipeDown(velocity: .fast)
        }

        let whole = element(app, "workout.round.completeAll")
        XCTAssertTrue(whole.waitForExistence(timeout: 10), "« Valider tout le tour » n'apparaît pas")
        XCTAssertTrue(scrollTo(whole, in: app, maxSwipes: 4), "« Valider tout le tour » n'est pas atteignable")
        whole.tap()
        // Le premier repos demande l'autorisation des notifications.
        dismissSystemAlert(timeout: 5)
        let skip = element(app, "workout.rest.skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "le repos ne se lance pas à la fin du tour")
        capture("s4-\(look.name)-triset-repos")
        element(app, "workout.rest.ring").tap()
        let collapse = element(app, "workout.rest.collapse")
        XCTAssertTrue(collapse.waitForExistence(timeout: 5), "le repos ne s'agrandit pas")
        capture("s4b-\(look.name)-triset-repos-grand")
        collapse.tap()

        XCUIDevice.shared.press(.home)
        capture("s5-\(look.name)-triset-ilot")
        let lock = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: lock) {
            XCUIDevice.shared.perform(lock)
            Thread.sleep(forTimeInterval: 1.5)
            XCUIDevice.shared.perform(lock)
            dismissSystemAlert(timeout: 1)
            capture("s6-\(look.name)-triset-ecran-verrouille")
            // Déverrouille pour la suite.
            let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99))
            bottom.press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        }
        app.terminate()
    }

    /// Ouvre la séance prévue, passe par « Avant de commencer » et la démarre.
    private func startPlannedWorkout(_ look: Look, prefix: String) -> XCUIApplication {
        let app = launch(look, link: "fadiotest://training")
        let start = element(app, "training.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10), "le bouton de la séance du jour n'apparaît pas")
        XCTAssertTrue(scrollTo(start, in: app, maxSwipes: 3), "le bouton de la séance du jour n'est pas atteignable")
        start.tap()
        let begin = element(app, "workout.preview.start")
        XCTAssertTrue(begin.waitForExistence(timeout: 15), "« Avant de commencer » n'apparaît pas")
        capture("\(prefix)-\(look.name)-avant")
        begin.tap()
        return app
    }

    /// Le parcours entier : fil, feuille, muscles, cardio avec objectif dépassé, fin de séance, bilan.
    func testYLiveCardioAndFinish() {
        let look = frLight
        let app = startPlannedWorkout(look, prefix: "t0")
        let done = element(app, "workout.round.done")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "la séance ne démarre pas")
        capture("t1-\(look.name)-fil")
        done.tap()

        element(app, "workout.mode.table").tap()
        capture("t2-\(look.name)-feuille")
        app.swipeUp()
        capture("t2b-\(look.name)-feuille-suite")
        app.swipeDown()
        app.swipeDown()
        element(app, "workout.mode.flow").tap()

        element(app, "workout.muscles").tap()
        capture("t3-\(look.name)-muscles")
        app.swipeDown(velocity: .fast)
        // La fiche finit de se refermer : un appui pendant ce temps serait perdu.
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForNonExistence(timeout: 5), "la fiche des muscles ne se ferme pas")
        let info = element(app, "workout.info")
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        info.tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 5), "la fiche de la séance ne s'ouvre pas")
        capture("t4-\(look.name)-la-seance")
        app.navigationBars.buttons.firstMatch.tap()

        // Le tapis, plus bas dans « Ensuite ».
        let go = element(app, "workout.flow.go")
        XCTAssertTrue(scrollTo(go, in: app), "le cardio n'est pas proposé dans le fil")
        go.tap()
        let goal = element(app, "workout.cardio.goal")
        XCTAssertTrue(goal.waitForExistence(timeout: 5), "la carte cardio ne s'ouvre pas")
        capture("t5-\(look.name)-cardio")
        goal.tap()
        // L'objectif proposé (20 min) doit être au milieu : toucher le milieu écrit, il ne change pas la valeur.
        XCTAssertTrue(element(app, "workout.wheel.minutes").waitForExistence(timeout: 5), "la roulette n'apparaît pas")
        Thread.sleep(forTimeInterval: 1)
        capture("t5b-\(look.name)-roulette-ouverte")
        for (wheel, digits) in [("workout.wheel.minutes", "00"), ("workout.wheel.seconds", "15")] {
            let column = element(app, wheel)
            XCTAssertTrue(column.waitForExistence(timeout: 5), "la roulette n'apparaît pas")
            column.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "\(wheel) : toucher le chiffre du milieu n'ouvre pas le clavier")
            app.typeText(digits)
            // Le clavier se referme et la feuille redescend : attendre avant de viser la colonne suivante.
            Thread.sleep(forTimeInterval: 1.5)
        }
        capture("t6-\(look.name)-roulette")
        element(app, "workout.wheel.save").tap()
        element(app, "workout.cardio.start").tap()
        dismissSystemAlert(timeout: 3)
        capture("t7-\(look.name)-cardio-chrono")
        Thread.sleep(forTimeInterval: 13)
        capture("t8-\(look.name)-cardio-objectif")
        let stop = element(app, "workout.cardio.stop")
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        let save = element(app, "workout.cardio.save")
        XCTAssertTrue(save.waitForExistence(timeout: 5), "le tour ne se valide pas")
        capture("t9-\(look.name)-cardio-a-valider")
        XCTAssertTrue(scrollTo(save, in: app, maxSwipes: 3))
        save.tap()

        element(app, "workout.end").tap()
        XCTAssertTrue(element(app, "workout.finish.save").waitForExistence(timeout: 5), "« Terminer la séance » n'apparaît pas")
        capture("u1-\(look.name)-fin")
        app.swipeUp()
        capture("u2-\(look.name)-fin-calories")
        app.swipeUp()
        capture("u3-\(look.name)-fin-partage")
        let finish = element(app, "workout.finish.save")
        XCTAssertTrue(finish.isEnabled, "« Enregistrer » reste grisé")
        finish.tap()
        XCTAssertTrue(element(app, "workout.summary.close").waitForExistence(timeout: 15), "le bilan n'apparaît pas")
        capture("v1-\(look.name)-bilan")
        app.swipeUp()
        capture("v2-\(look.name)-bilan-suite")
        app.terminate()
    }

    func testTodayLargeText() {
        let app = launch(frLargeText)
        capture("c-\(frLargeText.name)-aujourdhui")
        app.swipeUp()
        capture("c-\(frLargeText.name)-aujourdhui-suite")
        app.terminate()
    }

    /// Un bouton dont le libellé commence par ce texte (les cartes à choix lisent aussi leur détail).
    private func button(_ app: XCUIApplication, startingWith text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    /// L'inscription d'une personne inconnue, question par question, jusqu'au plan calculé.
    func testYOnboarding() {
        let look = frLight
        let app = launch(look, onboarding: true)
        let next = element(app, "onboarding.continue")
        var index = 0
        /// Répond, photographie, puis passe à la suite.
        func step(_ name: String, file: StaticString = #filePath, line: UInt = #line, answer: () -> Void = {}) {
            answer()
            index += 1
            capture(String(format: "zu%02d-inscription-%@-%@", index, name, look.name))
            XCTAssertTrue(next.waitForExistence(timeout: 5) && next.isEnabled, "« \(name) » : on ne peut pas continuer", file: file, line: line)
            next.tap()
        }
        func choose(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
            let card = button(app, startingWith: text)
            XCTAssertTrue(card.waitForExistence(timeout: 10), "« \(text) » n'apparaît pas", file: file, line: line)
            card.tap()
        }

        XCTAssertFalse(next.isEnabled, "sans prénom, on ne continue pas")
        step("prenom") {
            let name = app.textFields.firstMatch
            name.tap()
            name.typeText("Camille")
        }
        step("objectif") { choose("Perdre du poids") }
        let manual = element(app, "onboarding.health.manual")
        if manual.waitForExistence(timeout: 5) {
            capture("zu02b-inscription-sante-\(look.name)")
            manual.tap()
        }
        step("sexe") { choose("Femme") }
        step("naissance") {
            let year = app.pickerWheels.element(boundBy: 2)
            XCTAssertTrue(year.waitForExistence(timeout: 5), "la roue de la date n'apparaît pas")
            year.adjust(toPickerWheelValue: "1994")
        }
        step("taille")
        step("poids")
        step("travail") { choose("Debout par moments") }
        step("seances")
        step("pas")
        step("poids-vise") {
            choose("Poids visé")
            let done = app.buttons["OK"]
            XCTAssertTrue(done.waitForExistence(timeout: 5), "la roulette du poids visé ne s'ouvre pas")
            capture("zu10b-inscription-roulette-poids-vise-\(look.name)")
            done.tap()
            choose("Tranquille")
        }
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        capture("zu12-inscription-plan-\(look.name)")
        XCTAssertTrue(next.isEnabled, "le plan calculé peut être enregistré")
        app.swipeUp()
        capture("zu13-inscription-plan-suite-\(look.name)")
        app.terminate()
    }

    /// Réglages › Objectif et plan, jusqu'en bas, et une de ses questions.
    func testYPlanSettings() {
        for look in [frLight, frDark] {
            let app = launch(look, link: "fadiotest://screen/goal-plan")
            let height = button(app, startingWith: "Taille")
            XCTAssertTrue(app.navigationBars["Objectif et plan"].waitForExistence(timeout: 10), "le plan ne s'ouvre pas")
            capture("zv1-plan-\(look.name)")
            app.swipeUp()
            capture("zv2-plan-suite-\(look.name)")
            app.swipeUp()
            capture("zv3-plan-fin-\(look.name)")
            XCTAssertTrue(scrollBack(to: height, in: app) || scrollTo(height, in: app), "la taille n'est pas atteignable")
            height.tap()
            XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5), "la roulette ne s'ouvre pas")
            capture("zv4-plan-taille-\(look.name)")
            app.terminate()
        }
    }

    /// Remonte jusqu'à ce que l'élément soit atteignable.
    private func scrollBack(to target: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<6 where !(target.exists && target.isHittable) { app.swipeDown() }
        return target.exists && target.isHittable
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
            ("zo-ajouter-un-ami", "fadiotest://screen/invite"),
            ("zp-recherche-personne", "fadiotest://social/lea"),
            ("zq-qr-code", "fadiotest://screen/qr-code"),
            ("zr-publier", "fadiotest://screen/new-post"),
            ("zs-commentaires", "fadiotest://post/p1"),
            ("zd-poids", "fadiotest://log/weight"),
            ("ze-recuperation", "fadiotest://log/recovery"),
            ("zg-connexions", "fadiotest://screen/connections"),
            ("zh-integrations", "fadiotest://screen/integrations"),
            ("zj-reglages-notifications", "fadiotest://screen/notification-settings"),
            ("zk-rappels", "fadiotest://screen/reminders"),
            ("zl-plan", "fadiotest://screen/goal-plan"),
            ("zm-badges", "fadiotest://screen/badges"),
            ("zn-mois", "fadiotest://screen/month"),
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
