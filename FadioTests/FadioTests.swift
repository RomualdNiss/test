import SwiftUI
import XCTest
import UIKit
import FadioFeatures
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
        XCTAssertEqual(try string("tab.today", "fr"), "Aujourd'hui")
        XCTAssertEqual(try string("tab.today", "en"), "Today")
        XCTAssertEqual(try string("settings.delete", "fr"), "Supprimer mon compte")
    }

    /// Tous les dessins du catalogue sont dans l'app et se décodent (échantillon régulier : décoder les 4 000 serait long).
    @MainActor
    func testExerciseDrawingsShipWithTheApp() async throws {
        let entries = ExerciseMedia.index.entries
        XCTAssertGreaterThanOrEqual(entries.count, 1426)
        XCTAssertEqual(Set(entries.map(\.exerciseId)).count, entries.count)
        for (offset, entry) in entries.enumerated() {
            for suffix in ["-0", "-1", "-p"] {
                let name = entry.id + suffix
                XCTAssertNotNil(ExerciseMedia.url(name), name)
                guard offset.isMultiple(of: 97) else { continue }
                let image = await ExerciseMedia.image(name)
                XCTAssertEqual(image?.size.width, suffix == "-p" ? 240 : 640, name)
            }
        }
        let keys = Set(entries.map(\.key))
        for group in ExerciseBasics.allCases {
            XCTAssertEqual(group.keys.filter { !keys.contains($0) }, [], "exercices de base inconnus : \(group)")
        }
        XCTAssertNotNil(ExerciseMedia.url("3318"), "l'animation complète du swing")
        XCTAssertTrue(ExerciseMedia.hasMedia(Exercise(id: "x", key: "gv-0313")))
        XCTAssertFalse(ExerciseMedia.hasMedia(Exercise(id: "x", name: "Exercice perso", isCustom: true)))
    }

    func testPluralPendingCount() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "fr", ofType: "lproj"))
        let fr = try XCTUnwrap(Bundle(path: path))
        let format = fr.localizedString(forKey: "sync.offline.pending %lld", value: "MISSING", table: nil)
        XCTAssertEqual(String.localizedStringWithFormat(format, 1), "Hors ligne · 1 geste en attente")
        XCTAssertEqual(String.localizedStringWithFormat(format, 3), "Hors ligne · 3 gestes en attente")
    }

    func testDesignSystemTokensAndMascotShip() throws {
        let tokens = ["Violet", "VioletText", "CoralFill", "SkyFill", "AmberFill", "Amber",
                      "SuccessFill", "Surface2", "Ink2", "Ink3", "Line", "Track"]
        for name in tokens {
            let color = try XCTUnwrap(UIColor(named: name), name)
            let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            XCTAssertNotEqual(light, dark, "\(name) doit avoir une variante sombre")
        }
        for pose in MascotPose.allCases {
            XCTAssertNotNil(UIImage(named: pose.imageName), pose.rawValue)
        }
    }

    /// Un symbole inconnu d'iOS laisserait un badge vide, sans erreur.
    func testEveryBadgeSymbolExists() {
        for name in BadgeArt.allSymbols {
            XCTAssertNotNil(UIImage(systemName: name), "symbole inconnu : \(name)")
        }
    }

    /// L'ancien logo en aplat ne revient pas dans l'app.
    func testFlatLogoIsGone() {
        XCTAssertNil(UIImage(named: "fadio-logo"))
        XCTAssertNotNil(UIImage(named: "mascot-icon"))
    }

    /// Les badges et le logo des partages, gardés en captures.
    @MainActor
    func testBadgeCaptures() {
        let keys = ["perfect_weeks_1", "perfect_weeks_12", "workouts_100", "first_pr", "steps_day_20k", "volume_10t", "hydration_streak_30",
                    "early_workouts_5", "late_workouts_25", "weekend_doubles_1", "regular_weeks_12", "workout_on_12_25", "workout_on_01_01",
                    "workout_on_10_31", "friday13_workouts", "birthday_workouts"]
        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(alignment: .leading, spacing: 12) {
                FadioLogoMark(size: 36, nameColor: .fadioInk)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(84)), count: 4), spacing: 12) {
                    ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                        BadgeMedal(art: .make(key: key), tier: BadgeTier.allCases[index % 5], count: index == 0 ? 12 : 1)
                    }
                    BadgeMedal(art: .make(key: "workouts_50"), look: .locked)
                    BadgeMedal(art: .mystery, look: .mystery)
                }
            }
            .padding(20)
            .background(Color.fadioBackground)
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            guard let image = renderer.uiImage else { return XCTFail("les badges ne se dessinent pas") }
            let attachment = XCTAttachment(image: image)
            attachment.name = "badges-\(scheme == .dark ? "sombre" : "clair")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// L'ouverture de l'app une fois le logo posé, gardée en captures.
    @MainActor
    func testLaunchCaptures() {
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: LaunchView(isAnimated: false)
                .frame(width: 393, height: 852)
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            guard let image = renderer.uiImage else { return XCTFail("l'ouverture ne se dessine pas") }
            let attachment = XCTAttachment(image: image)
            attachment.name = "ouverture-\(scheme == .dark ? "sombre" : "clair")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testBrandColorsExistInLightAndDark() throws {
        for name in ["AccentColor", "Sky", "Coral", "Success", "Background", "Surface", "Ink"] {
            let color = try XCTUnwrap(UIColor(named: name), name)
            let light = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            XCTAssertNotEqual(light, dark, "\(name) doit avoir une variante sombre")
        }
    }

    func testConfigReadsCompleteValues() throws {
        let config = try AppConfig.load(from: [
            "FadioAPIBaseURL": "https://fit-track-eight-iota.vercel.app/api/v2",
            "FadioSupabaseURL": "https://projet.supabase.co",
            "FadioSupabaseAnonKey": "cle",
        ]).get()
        XCTAssertEqual(config.apiBaseURL.absoluteString, "https://fit-track-eight-iota.vercel.app/api/v2")
        XCTAssertEqual(config.supabaseAnonKey, "cle")
    }

    func testConfigReportsWhatIsMissing() {
        let result = AppConfig.load(from: [
            "FadioAPIBaseURL": "https://fit-track-eight-iota.vercel.app/api/v2",
            "FadioSupabaseURL": "",
            "FadioSupabaseAnonKey": "$(SUPABASE_ANON_KEY)",
        ])
        XCTAssertEqual(result, .failure(.missing(["SUPABASE_URL", "SUPABASE_ANON_KEY"])))
    }

    func testConfigRefusesPlainHTTP() {
        let result = AppConfig.load(from: [
            "FadioAPIBaseURL": "http://exemple.fr/api/v2",
            "FadioSupabaseURL": "https://projet.supabase.co",
            "FadioSupabaseAnonKey": "cle",
        ])
        XCTAssertEqual(result, .failure(.missing(["API_BASE_URL"])))
    }

    func testBuiltAppPointsAtProductionAPI() {
        XCTAssertEqual(Bundle.main.infoDictionary?["FadioAPIBaseURL"] as? String, "https://fit-track-eight-iota.vercel.app/api/v2")
    }
}
