import SwiftUI
import UIKit
import XCTest
import FadioFeatures

/// Les widgets et la Live Activity, dessinés aux tailles d'iOS et gardés en captures (artefact « screenshots ») :
/// l'extension n'a pas d'écran que les tests d'interface puissent ouvrir. Ses vues sont compilées aussi dans
/// cette cible (`project.yml`). La mascotte manque ici : ses images sont dans le catalogue de l'extension.
@MainActor
final class WidgetRenderTests: XCTestCase {
    private let small = CGSize(width: 158, height: 158)
    private let medium = CGSize(width: 338, height: 158)
    private let circle = CGSize(width: 72, height: 72)
    /// La largeur de l'écran verrouillé sur le plus petit iPhone pris en charge (375 points, marges d'iOS déduites).
    private let lockWidth: CGFloat = 359

    private func render<Content: View>(_ name: String, size: CGSize, margin: CGFloat = 16, background: Color = WidgetPalette.surface,
                                       @ViewBuilder _ content: () -> Content) {
        let drawn = content()
        for scheme in [ColorScheme.light, .dark] {
            let view = drawn
                .padding(margin)
                .frame(width: size.width, height: size.height)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            guard let image = renderer.uiImage else { return XCTFail("\(name) ne se dessine pas") }
            let attachment = XCTAttachment(image: image)
            attachment.name = "widget-\(name)-\(scheme == .dark ? "sombre" : "clair")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// Le rectangle de l'écran verrouillé, à sa plus petite taille : ce qui dépasse serait coupé par iOS.
    private func lock<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) {
        let view = content()
        let host = UIHostingController(rootView: view)
        let height = host.sizeThatFits(in: CGSize(width: 157, height: 400)).height
        XCTAssertLessThanOrEqual(height, 72, "\(name) dépasse le rectangle de l'écran verrouillé")
        render(name, size: CGSize(width: 157, height: 72), margin: 0) { view }
    }

    // MARK: Données

    private func card(rest: TimeInterval? = nil, paused: Bool = false, triset: Bool = true, summary: Bool = false) -> LiveSessionCard {
        LiveSessionCard(
            title: "Développé militaire haltères", detail: "Série 2 sur 4 · 22,5 kg × 10", next: "Dips lestés · 12,5 kg × 12",
            restStartedAt: rest.map { _ in Date.now }, restEndsAt: rest.map { Date.now.addingTimeInterval($0) },
            completedSets: 7, totalSets: 16, isPaused: paused,
            clockStart: paused || summary ? nil : Date.now.addingTimeInterval(-3_930), pausedElapsed: paused ? 1_390 : nil,
            pills: triset ? [.init(letter: "A", isDone: true, isCurrent: false), .init(letter: "B", isDone: false, isCurrent: true),
                             .init(letter: "C", isDone: false, isCurrent: false)] : nil,
            roundNumber: triset ? 2 : nil, roundTotal: triset ? 4 : nil, reps: 10,
            summary: summary ? .init(durationSec: 3_120, sets: 16, volumeKg: 4_350) : nil)
    }

    private var snapshot: WidgetSnapshot { SnapshotEntry.sample.snapshot! }

    // MARK: Séance

    /// Un tapis lancé depuis 12 min 34, avec ou sans objectif de 20 minutes.
    private func cardioCard(goal: Bool = false) -> LiveSessionCard {
        let start = Date.now.addingTimeInterval(-754)
        return LiveSessionCard(title: "Tapis de course", detail: goal ? "Objectif 20:00" : "Temps libre", next: "Dips · 12 reps",
                               completedSets: 10, totalSets: 13, clockStart: start,
                               cardio: .init(goalStartedAt: goal ? start : nil, goalEndsAt: goal ? start.addingTimeInterval(1_200) : nil))
    }

    func testLockScreenActivityFitsAndRenders() {
        let states: [(String, LiveSessionCard)] = [
            ("travail", card()), ("repos", card(rest: 75)), ("pause", card(paused: true)),
            ("simple", card(triset: false)), ("bilan", card(summary: true)),
            ("cardio", cardioCard()), ("cardio-objectif", cardioCard(goal: true)),
        ]
        for (name, card) in states {
            let view = WorkoutLockScreenView(sessionName: "Push · Pectoraux et épaules", card: card)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            let host = UIHostingController(rootView: view)
            let height = host.sizeThatFits(in: CGSize(width: lockWidth, height: 600)).height
            XCTAssertLessThanOrEqual(height, 160, "\(name) : iOS coupe la Live Activity au-delà de 160 points")
            render("ecran-verrouille-\(name)", size: CGSize(width: lockWidth, height: height), margin: 0, background: LivePalette.background) { view }
        }
    }

    func testWorkoutWidget() {
        render("seance-petit-travail", size: small) { LiveSmall(card: card(), date: .now) }
        render("seance-petit-repos", size: small) { LiveSmall(card: card(rest: 75), date: .now) }
        render("seance-moyen-travail", size: medium) { LiveMedium(sessionName: "Push", card: card(), date: .now) }
        render("seance-moyen-repos", size: medium) { LiveMedium(sessionName: "Push", card: card(rest: 75), date: .now) }
        render("seance-petit-cardio", size: small) { LiveSmall(card: cardioCard(goal: true), date: .now) }
        render("seance-moyen-cardio", size: medium) { LiveMedium(sessionName: "Push", card: cardioCard(goal: true), date: .now) }
        lock("seance-verrouille-cardio") { WorkoutLock(entry: WorkoutEntry(date: .now, sessionName: "Push", live: cardioCard()), family: .accessoryRectangular) }
        let next = NextWorkout(name: "Pull", exerciseCount: 6, setCount: 20)
        render("seance-petit-prochaine", size: small) { NextWorkoutView(next: next, hasData: true, isWide: false) }
        render("seance-moyen-prochaine", size: medium) { NextWorkoutView(next: next, hasData: true, isWide: true) }
        let done = NextWorkout(name: "Pull", doneTodayName: "Push", isDoneToday: true)
        render("seance-petit-faite", size: small) { NextWorkoutView(next: done, hasData: true, isWide: false) }
        let entries: [(String, WorkoutEntry)] = [
            ("travail", WorkoutEntry(date: .now, sessionName: "Push", live: card())),
            ("repos", WorkoutEntry(date: .now, sessionName: "Push", live: card(rest: 75))),
            ("prochaine", WorkoutEntry(date: .now, next: next)),
        ]
        for (name, entry) in entries {
            lock("seance-verrouille-\(name)") { WorkoutLock(entry: entry, family: .accessoryRectangular) }
            render("seance-rond-\(name)", size: circle, margin: 0) { WorkoutLock(entry: entry, family: .accessoryCircular) }
        }
        render("seance-petit-vide", size: small) { NextWorkoutView(next: nil, hasData: false, isWide: false) }
    }

    // MARK: Journée

    func testNutritionAndWaterWidgets() {
        render("calories", size: small) { CaloriesSmall(snapshot: snapshot) }
        var over = snapshot
        over.kcalIn = 2_610
        over.kcalRemaining = -230
        over.kcalStatus = "over"
        render("calories-depasse", size: small) { CaloriesSmall(snapshot: over) }
        render("macros-petit", size: small) { MacrosSmall(snapshot: snapshot) }
        render("macros-moyen", size: medium) { MacrosMedium(snapshot: snapshot) }
        lock("macros-verrouille") { MacrosLock(snapshot: snapshot) }
        var past = snapshot
        past.proteinGrams = 182
        lock("macros-verrouille-depasse") { MacrosLock(snapshot: past) }
        render("proteines-rond", size: circle, margin: 0) { ProteinLock(snapshot: snapshot) }
        for (name, liters) in [("vide", 0), ("milieu", 1.25), ("plein", 2.5)] {
            var water = snapshot
            water.waterLiters = liters
            render("eau-\(name)", size: small, margin: 0) {
                WaterWidgetView(entry: SnapshotEntry(date: .now, snapshot: water))
                    .padding(16)
                    .background(WaterFill(fraction: water.waterFraction ?? 0))
            }
        }
        render("jour-petit", size: small) { SmallToday(snapshot: snapshot) }
        render("jour-moyen", size: medium) { MediumToday(snapshot: snapshot) }
        let large = CGSize(width: 338, height: 354)
        render("jour-grand", size: large) { LargeToday(snapshot: snapshot) }

        // Rien de noté, puis une journée qui vient de commencer : aucune ligne ne disparaît.
        var bare = WidgetSnapshot(day: snapshot.day, timeZoneID: snapshot.timeZoneID, generatedAt: .now, nextAction: .weighIn)
        bare.kcalGoal = 3_228
        bare.kcalRemaining = 3_228
        bare.waterGoalLiters = 3.5
        bare.stepsGoal = 12_500
        let fresh = snapshot.displayed(at: .now.addingTimeInterval(24 * 3_600))
        XCTAssertTrue(fresh.isNewDay)
        for (name, value) in [("sans-donnees", bare), ("nouvelle-journee", fresh), ("depasse", over)] {
            render("jour-petit-\(name)", size: small) { SmallToday(snapshot: value) }
            render("jour-moyen-\(name)", size: medium) { MediumToday(snapshot: value) }
            render("jour-grand-\(name)", size: large) { LargeToday(snapshot: value) }
        }
        // Le plus petit widget moyen pris en charge (iPhone SE).
        render("jour-moyen-se", size: CGSize(width: 321, height: 148)) { MediumToday(snapshot: bare) }
        render("calories-nouvelle-journee", size: small) { CaloriesSmall(snapshot: fresh) }
    }

    // MARK: Repas rapide, jeûne, poids, semaine

    func testQuickMealsWidget() {
        var foods = QuickMealsEntry.sample.snapshot!
        render("repas-petit", size: small) { QuickMealsGrid(snapshot: foods, date: .now, columns: 1) }
        render("repas-moyen", size: medium) { QuickMealsGrid(snapshot: foods, date: .now, columns: 2) }
        foods.foods = Array(foods.foods.prefix(2))
        foods.lastAdded = .init(name: "Fromage blanc à la vanille", at: .now)
        render("repas-moyen-deux-aliments", size: medium) { QuickMealsGrid(snapshot: foods, date: .now, columns: 2) }
        XCTAssertEqual(QuickMealsGrid.cells(foods: 6, columns: 2, column: 1), 3..<6)
        XCTAssertEqual(QuickMealsGrid.cells(foods: 2, columns: 2, column: 0), 0..<2)
        XCTAssertEqual(QuickMealsGrid.cells(foods: 2, columns: 2, column: 1), 2..<3)
        render("repas-petit-ajoute", size: small) { QuickMealsGrid(snapshot: foods, date: .now, columns: 1) }
        render("repas-vide", size: small) { QuickMealsView(entry: QuickMealsEntry(date: .now, snapshot: QuickFoodsSnapshot())) }
    }

    func testFastingSurfaces() {
        let running = FastingSession(start: .now.addingTimeInterval(-11.5 * 3_600), plan: .sixteenEight)
        let reached = FastingSession(start: .now.addingTimeInterval(-16.2 * 3_600), plan: .sixteenEight)
        for (name, session, isReached) in [("en-cours", running, false), ("atteint", reached, true)] {
            let view = FastingLockScreenView(session: session, isReached: isReached)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            let height = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: lockWidth, height: 600)).height
            XCTAssertLessThanOrEqual(height, 160, "jeûne \(name) : iOS coupe la Live Activity au-delà de 160 points")
            render("jeune-ecran-verrouille-\(name)", size: CGSize(width: lockWidth, height: height), margin: 0, background: LivePalette.background) { view }
            render("jeune-petit-\(name)", size: small) { FastingSmall(snapshot: .init(session: session), date: .now) }
            lock("jeune-rectangle-\(name)") { FastingLock(session: session, date: .now) }
            render("jeune-rond-\(name)", size: circle, margin: 0) { FastingCircle(session: session, date: .now) }
        }
        render("jeune-petit-repos", size: small) { FastingSmall(snapshot: .init(), date: .now) }
        lock("jeune-rectangle-repos") { FastingLock(session: nil, date: .now) }
    }

    func testFastingTimeline() {
        let now = Date.now
        XCTAssertEqual(FastingProvider.dates(for: nil, from: now), [now])
        let session = FastingSession(start: now, plan: .fourteenTen)
        let dates = FastingProvider.dates(for: session, from: now)
        XCTAssertEqual(dates.last, session.targetEnd)
        XCTAssertEqual(dates.count, 14 * 4 + 1)
        XCTAssertEqual(dates, dates.sorted())
    }

    func testWeightWidget() throws {
        let snapshot = WeightWidgetSnapshot.sample
        let latest = try XCTUnwrap(snapshot.visible(at: .now).last)
        render("poids-petit", size: small) { WeightSmall(snapshot: snapshot, latest: latest, date: .now) }
        render("poids-moyen", size: medium) { WeightMedium(snapshot: snapshot, latest: latest, date: .now) }
        lock("poids-rectangle") { WeightLock(snapshot: snapshot, latest: latest, date: .now) }
        let single = WeightWidgetSnapshot(points: [latest], timeZoneID: TimeZone.current.identifier)
        render("poids-petit-une-pesee", size: small) { WeightSmall(snapshot: single, latest: latest, date: .now) }
    }

    func testSportWeekWidget() {
        let week = SportWeekSnapshot.sample
        // Le vendredi, jour de la séance prévue de l'exemple.
        let today = week.weekStart.adding(days: 4)
        render("semaine-petit", size: small) { SportWeekSmall(week: week, today: today) }
        render("semaine-moyen", size: medium) { SportWeekMedium(week: week, today: today) }
        lock("semaine-rectangle") { SportWeekLock(week: week, today: today) }
        let empty = SportWeekSnapshot(weekStart: week.weekStart, days: week.days.map { .init(day: $0.day) }, streakWeeks: 0, timeZoneID: "Europe/Paris")
        render("semaine-petit-vide", size: small) { SportWeekSmall(week: empty, today: today) }
        XCTAssertEqual(SportWeekMedium.letters.count, 7)
    }

    // MARK: Thème

    /// Le fond d'une activité en direct, en clair puis en sombre : le choix fait dans l'app l'emporte.
    func testThemeChoiceFixesTheColors() {
        func red(_ preference: AppearancePreference, on style: UIUserInterfaceStyle) -> CGFloat {
            var red: CGFloat = 0
            UIColor(WidgetTheme.color(WidgetPalette.surface, for: preference))
                .resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&red, green: nil, blue: nil, alpha: nil)
            return red
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            XCTAssertGreaterThan(red(.light, on: style), 0.95)
            XCTAssertLessThan(red(.dark, on: style), 0.2)
        }
        XCTAssertGreaterThan(red(.system, on: .light), 0.95)
        XCTAssertLessThan(red(.system, on: .dark), 0.2)
        XCTAssertNil(WidgetTheme.forced(.system))
    }
}
