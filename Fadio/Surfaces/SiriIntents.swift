import AppIntents
import Foundation
import FadioFeatures

// Intents propres à l'app (Siri, Raccourcis, Spotlight). Ceux qu'utilisent aussi les widgets
// (`SurfaceAddWaterIntent`, `SurfaceStartWorkoutIntent`, `SurfaceStartFastIntent`…) sont dans `FadioShared/SurfaceIntents.swift`.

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

/// Les quantités d'eau que Siri comprend dans la phrase. (Une phrase Siri n'accepte pas de nombre libre :
/// pour une autre quantité, « Ajouter de l'eau » existe dans Raccourcis avec un champ en millilitres.)
enum SurfaceWaterAmount: String, AppEnum, CaseIterable {
    case cl15, cl20, cl25, cl30, cl33, cl40, cl50, cl60, cl75, l1, l1half

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "surfaces.water.type"
    static let caseDisplayRepresentations: [SurfaceWaterAmount: DisplayRepresentation] = [
        .cl15: DisplayRepresentation(title: "surfaces.water.cl15", synonyms: ["surfaces.water.cl15.spoken", "surfaces.water.cl15.ml", "surfaces.water.word.cup"]),
        .cl20: DisplayRepresentation(title: "surfaces.water.cl20", synonyms: ["surfaces.water.cl20.spoken", "surfaces.water.cl20.ml"]),
        .cl25: DisplayRepresentation(title: "surfaces.water.cl25", synonyms: ["surfaces.water.cl25.spoken", "surfaces.water.cl25.ml", "surfaces.water.word.glass"]),
        .cl30: DisplayRepresentation(title: "surfaces.water.cl30", synonyms: ["surfaces.water.cl30.spoken", "surfaces.water.cl30.ml"]),
        .cl33: DisplayRepresentation(title: "surfaces.water.cl33", synonyms: ["surfaces.water.cl33.spoken", "surfaces.water.cl33.ml"]),
        .cl40: DisplayRepresentation(title: "surfaces.water.cl40", synonyms: ["surfaces.water.cl40.spoken", "surfaces.water.cl40.ml"]),
        .cl50: DisplayRepresentation(title: "surfaces.water.cl50", synonyms: ["surfaces.water.cl50.spoken", "surfaces.water.cl50.ml", "surfaces.water.word.flask"]),
        .cl60: DisplayRepresentation(title: "surfaces.water.cl60", synonyms: ["surfaces.water.cl60.spoken", "surfaces.water.cl60.ml"]),
        .cl75: DisplayRepresentation(title: "surfaces.water.cl75", synonyms: ["surfaces.water.cl75.spoken", "surfaces.water.cl75.ml"]),
        .l1: DisplayRepresentation(title: "surfaces.water.l1", synonyms: ["surfaces.water.l1.spoken", "surfaces.water.l1.ml", "surfaces.water.word.bottle"]),
        .l1half: DisplayRepresentation(title: "surfaces.water.l1half", synonyms: ["surfaces.water.l1half.spoken", "surfaces.water.l1half.ml"]),
    ]

    var milliliters: Int {
        switch self {
        case .cl15: return 150
        case .cl20: return 200
        case .cl25: return 250
        case .cl30: return 300
        case .cl33: return 330
        case .cl40: return 400
        case .cl50: return 500
        case .cl60: return 600
        case .cl75: return 750
        case .l1: return 1000
        case .l1half: return 1500
        }
    }
}

/// « Ajoute 25 cl d'eau dans Fadio » ; sans quantité, Siri demande combien.
struct SurfaceDrinkWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.drink.title"
    static let description = IntentDescription("surfaces.intent.drink.description")

    @Parameter(title: "surfaces.water.type", requestValueDialog: IntentDialog("surfaces.intent.drink.ask"))
    var amount: SurfaceWaterAmount

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await SurfaceActions.logWater(milliliters: amount.milliliters)
        let added = SurfaceText.water(Double(amount.milliliters) / 1000)
        if let (drunk, goal) = SurfaceActions.waterToday() {
            return .result(dialog: IntentDialog(LocalizedStringResource(
                "surfaces.intent.drink.total \(added) \(SurfaceText.water(drunk)) \(SurfaceText.water(goal))")))
        }
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.drink.done \(added)")))
    }
}

enum SurfaceText {
    /// « 25 cl », « 1,5 L ».
    static func water(_ liters: Double) -> String {
        let small = liters < 1
        return Measurement(value: small ? liters * 100 : liters, unit: small ? UnitVolume.centiliters : .liters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    static func grams(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.grams)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

/// « Ajoute un repas dans Fadio » : Siri demande quoi, lit ce qu'il a compris, et n'ajoute qu'après un oui.
struct SurfaceLogMealIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.meal.title"
    static let description = IntentDescription("surfaces.intent.meal.description")

    @Parameter(title: "surfaces.intent.meal.value", requestValueDialog: IntentDialog("surfaces.intent.meal.ask"))
    var meal: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let understood = try await SurfaceActions.readMeal(meal)
        let foods = understood.lines
            .map { String(localized: "surfaces.intent.meal.line \($0.name) \(SurfaceText.grams($0.grams))") }
            .formatted(.list(type: .and))
        if let kcal = understood.kcal {
            try await requestConfirmation(actionName: .add, dialog: IntentDialog(LocalizedStringResource(
                "surfaces.intent.meal.confirm.kcal \(foods) \(Int(kcal.rounded()))")))
        } else {
            try await requestConfirmation(actionName: .add, dialog: IntentDialog(LocalizedStringResource(
                "surfaces.intent.meal.confirm \(foods)")))
        }
        let slot = try await SurfaceActions.addMeal(understood)
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.meal.done \(NutritionText.slotName(slot))")))
    }
}

/// « Série faite dans Fadio » : valide la série en cours sans toucher l'iPhone, puis annonce la suite.
struct SurfaceSetDoneIntent: AppIntent {
    static let title: LocalizedStringResource = "surfaces.intent.set.title"
    static let description = IntentDescription("surfaces.intent.set.description")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await SurfaceActions.prepareWorkout()
        guard let result = await WorkoutCenter.shared.completeSetAloud() else { throw SurfaceIntentError.noWorkout }
        guard let next = result.next else {
            return .result(dialog: IntentDialog("surfaces.intent.set.last"))
        }
        if let rest = result.restSeconds {
            return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.set.rest \(rest) \(next)")))
        }
        return .result(dialog: IntentDialog(LocalizedStringResource("surfaces.intent.set.next \(next)")))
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

/// iOS accepte dix raccourcis au plus : la liste est pleine.
/// Les phrases Siri (traduites dans `AppShortcuts.xcstrings`, fragment `Strings/AppShortcuts.json`).
struct FadioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SurfaceDrinkWaterIntent(),
            phrases: [
                "Ajoute de l'eau dans \(.applicationName)",
                "Ajoute de l'eau sur \(.applicationName)",
                "J'ai bu de l'eau avec \(.applicationName)",
                "Ajoute \(\.$amount) d'eau dans \(.applicationName)",
                "Ajoute \(\.$amount) d'eau sur \(.applicationName)",
                "J'ai bu \(\.$amount) d'eau avec \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.water",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: SurfaceLogMealIntent(),
            phrases: [
                "Ajoute un repas dans \(.applicationName)",
                "Ajoute un repas sur \(.applicationName)",
                "Note ce que j'ai mangé dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.meal",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: SurfaceSetDoneIntent(),
            phrases: [
                "Série faite dans \(.applicationName)",
                "Série faite sur \(.applicationName)",
                "Valide ma série dans \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.set",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: SurfaceStartFastIntent(),
            phrases: [
                "Commence mon jeûne dans \(.applicationName)",
                "Démarre mon jeûne sur \(.applicationName)"
            ],
            shortTitle: "surfaces.shortcut.fast",
            systemImageName: "moon.fill"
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
