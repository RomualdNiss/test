import AppIntents
import Foundation
import FadioFeatures

// Intents propres à l'app (Siri, Raccourcis, Spotlight). Ceux qu'utilisent aussi les widgets
// (`SurfaceAddWaterIntent`, `SurfaceStartWorkoutIntent`) sont dans `FadioShared/SurfaceIntents.swift`.

/// Enregistre le poids du jour (remplace la pesée du jour).
struct SurfaceLogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.weight.title"
    static let description = IntentDescription("surfaces.intent.weight.description")

    @Parameter(title: "surfaces.intent.weight.value", requestValueDialog: IntentDialog("surfaces.intent.weight.ask"))
    var kilograms: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard (20...400).contains(kilograms) else { throw SurfaceIntentError.invalidWeight }
        try await SurfaceActions.logWeight(kilograms: kilograms)
        let formatted = Measurement(value: kilograms, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.weight.done \(formatted)")))
    }
}

/// Ouvre le viseur (code-barres ou photo de l'assiette).
struct SurfaceOpenCameraIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.camera.title"
    static let description = IntentDescription("surfaces.intent.camera.description")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceInbox.shared.receive(.camera(.auto))
        return .result()
    }
}

/// Ouvre l'onglet Aujourd'hui.
struct SurfaceOpenTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.today.title"
    static let description = IntentDescription("surfaces.intent.today.description")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceInbox.shared.receive(.today)
        return .result()
    }
}

/// Les espaces de l'app, tels que Siri et Raccourcis les proposent (les quatre onglets et le profil).
enum SurfaceSectionOption: String, AppEnum, CaseIterable {
    case today, training, nutrition, social, profile

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "surfaces.section.type"
    static let caseDisplayRepresentations: [SurfaceSectionOption: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: "surfaces.section.today", image: DisplayRepresentation.Image(systemName: "sun.max.fill")),
        .training: DisplayRepresentation(title: "surfaces.section.training", image: DisplayRepresentation.Image(systemName: "dumbbell.fill")),
        .nutrition: DisplayRepresentation(title: "surfaces.section.nutrition", image: DisplayRepresentation.Image(systemName: "fork.knife")),
        .social: DisplayRepresentation(title: "surfaces.section.social", image: DisplayRepresentation.Image(systemName: "person.2.fill")),
        .profile: DisplayRepresentation(title: "surfaces.section.profile", image: DisplayRepresentation.Image(systemName: "person.crop.circle.fill")),
    ]

    var section: SurfaceSection { SurfaceSection(rawValue: rawValue) ?? .today }
}

/// Ouvre un espace de l'app : Aujourd'hui, Entraînement, Nutrition, Social ou le profil.
struct SurfaceOpenSectionIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.section.title"
    static let description = IntentDescription("surfaces.intent.section.description")
    static let openAppWhenRun = true

    @Parameter(title: "surfaces.intent.section.value")
    var section: SurfaceSectionOption

    init() {}

    init(section: SurfaceSectionOption) {
        self.section = section
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        SurfaceInbox.shared.receive(section.section.link)
        return .result()
    }
}

/// « Que me reste-t-il aujourd'hui ? » : les restes calculés par l'API, lus à voix haute.
struct SurfaceRemainingTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.remaining.title"
    static let description = IntentDescription("surfaces.intent.remaining.description")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (remaining, isStale) = try await SurfaceActions.remainingToday()
        var sentence = RemainingSentence.make(remaining)
        if isStale {
            sentence += " " + String(localized: "surfaces.remaining.offline")
        }
        // Phrase déjà traduite : passée telle quelle (clé absente du catalogue → texte affiché tel quel).
        return .result(dialog: IntentDialog(LocalizedStringResource(String.LocalizationValue(sentence))))
    }
}

/// La phrase de Siri, à partir des restes de l'API.
enum RemainingSentence {
    static func make(_ remaining: RemainingToday) -> String {
        if remaining.isEmpty { return String(localized: "surfaces.remaining.none") }
        var parts: [String] = []
        if let kcal = remaining.kcal {
            let value = Int(abs(kcal).rounded())
            parts.append(kcal >= 0 ? String(localized: "surfaces.remaining.kcal \(value)")
                                   : String(localized: "surfaces.remaining.kcalOver \(value)"))
        }
        if let water = remaining.waterLiters, water > 0 {
            let liters = Measurement(value: water, unit: UnitVolume.liters)
                .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
            parts.append(String(localized: "surfaces.remaining.water \(liters)"))
        }
        if let steps = remaining.steps, steps > 0 {
            parts.append(String(localized: "surfaces.remaining.steps \(Int(steps.rounded()))"))
        }
        if parts.isEmpty { return String(localized: "surfaces.remaining.done") }
        return String(localized: "surfaces.remaining.sentence \(parts.formatted(.list(type: .and)))")
    }
}

/// Les phrases Siri (traduites dans `AppShortcuts.xcstrings`, fragment `Strings/AppShortcuts.json`).
struct FadioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SurfaceAddWaterIntent(),
            phrases: [
                "Ajoute de l'eau dans \(.applicationName)",
                "J'ai bu un verre d'eau avec \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.water",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: SurfaceLogWeightIntent(),
            phrases: [
                "Note mon poids dans \(.applicationName)",
                "Enregistre ma pesée dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.weight",
            systemImageName: "scalemass.fill"
        )
        AppShortcut(
            intent: SurfaceRemainingTodayIntent(),
            phrases: [
                "Que me reste-t-il aujourd'hui dans \(.applicationName)",
                "Mon bilan du jour dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.remaining",
            systemImageName: "chart.pie.fill"
        )
        AppShortcut(
            intent: SurfaceStartWorkoutIntent(),
            phrases: [
                "Démarre ma séance dans \(.applicationName)",
                "Reprends ma séance dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.workout",
            systemImageName: "dumbbell.fill"
        )
        AppShortcut(
            intent: SurfaceOpenCameraIntent(),
            phrases: [
                "Scanne un repas avec \(.applicationName)",
                "Photographie mon assiette avec \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.camera",
            systemImageName: "camera.viewfinder"
        )
        AppShortcut(
            intent: SurfaceOpenTodayIntent(),
            phrases: [
                "Ouvre ma journée dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.today",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: SurfaceOpenSectionIntent(),
            phrases: [
                "Ouvre \(\.$section) dans \(.applicationName)",
                "Montre-moi \(\.$section) dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.section",
            systemImageName: "square.grid.2x2.fill"
        )
    }
}
