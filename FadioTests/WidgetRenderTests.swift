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

    func testLockScreenActivityFitsAndRenders() {
        let states: [(String, LiveSessionCard)] = [
            ("travail", card()), ("repos", card(rest: 75)), ("pause", card(paused: true)),
            ("simple", card(triset: false)), ("bilan", card(summary: true)),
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
                WaterWidgetView(entry: SnapshotEntry(date: .now, snapshot: water, isCurrent: true))
                    .padding(16)
                    .background(WaterFill(fraction: water.waterFraction ?? 0))
            }
        }
        render("jour-petit", size: small) { SmallToday(snapshot: snapshot) }
        render("jour-moyen", size: medium) { MediumToday(snapshot: snapshot) }
        render("jour-grand", size: CGSize(width: 338, height: 354)) { LargeToday(snapshot: snapshot) }
    }
}
