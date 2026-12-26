import Foundation

/// Un moment de repas (`breakfast`, `lunch`…) et son libellé choisi par l'utilisateur.
public struct MealSlot: Codable, Equatable, Hashable, Sendable {
    public var key: String
    public var label: String?

    public init(key: String, label: String? = nil) {
        self.key = key
        self.label = label
    }
}

/// Le plan d'énergie (`goalPlan` des réglages, `energyPlan` du brouillon de plan).
/// Fusionné clé par clé côté serveur : n'envoyer que ce qui change.
public struct EnergyPlan: Codable, Equatable, Hashable, Sendable {
    /// Les macros conseillées au poids et au cap, recalculées avec le plan.
    public static let suggestedMacros = "suggested"
    /// Pour revenir à la répartition en % : une chaîne vide, car un champ `nil` ne part pas.
    public static let percentMacros = ""

    /// `beginner` | `intermediate` | … (liste non documentée : on garde le texte).
    public var level: String?
    /// `adaptive` (l'activité en plus s'ajoute) | `fixed`.
    public var kcalInMode: String?
    /// `suggested` (conseillées) | `floors` (minimums) | rien (en %).
    public var macroMode: String?
    public var proteinFloor: Double?
    /// `g/kg` | `g`.
    public var proteinFloorUnit: String?
    public var fatFloor: Double?
    public var fatFloorUnit: String?

    public init(level: String? = nil, kcalInMode: String? = nil, macroMode: String? = nil, proteinFloor: Double? = nil,
                proteinFloorUnit: String? = nil, fatFloor: Double? = nil, fatFloorUnit: String? = nil) {
        self.level = level
        self.kcalInMode = kcalInMode
        self.macroMode = macroMode
        self.proteinFloor = proteinFloor
        self.proteinFloorUnit = proteinFloorUnit
        self.fatFloor = fatFloor
        self.fatFloorUnit = fatFloorUnit
    }

    private enum CodingKeys: String, CodingKey {
        case level, kcalInMode, macroMode, proteinFloor, proteinFloorUnit, fatFloor, fatFloorUnit
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = c.lenientString(.level)
        kcalInMode = c.lenientString(.kcalInMode)
        macroMode = c.lenientString(.macroMode)
        proteinFloor = c.lenientDouble(.proteinFloor)
        proteinFloorUnit = c.lenientString(.proteinFloorUnit)
        fatFloor = c.lenientDouble(.fatFloor)
        fatFloorUnit = c.lenientString(.fatFloorUnit)
    }

    /// Vrai quand l'apport visé suit l'activité réelle du jour.
    public var isAdaptive: Bool { kcalInMode == "adaptive" }
}

/// `GET /settings` : objectifs chiffrés et plan d'énergie. Tout est facultatif.
public struct UserSettings: Decodable, Equatable, Sendable {
    public var kcalInGoal: Double?
    public var autoKcalGoal: Bool?
    public var proteinGoal: Double?
    public var carbsGoal: Double?
    public var fatGoal: Double?
    /// `grams` | `percent`… (on garde le texte).
    public var macroGoalMode: String?
    public var stepGoal: Double?
    /// Litres.
    public var hydrationGoal: Double?
    public var basalMetabolism: Double?
    public var kcalPerStep: Double?
    /// `deficit` | … (on garde le texte).
    public var outGoalMode: String?
    public var deficitTarget: Double?
    public var goalPlan: EnergyPlan?
    public var mealSlots: [MealSlot]?

    public init(kcalInGoal: Double? = nil, autoKcalGoal: Bool? = nil, proteinGoal: Double? = nil, carbsGoal: Double? = nil,
                fatGoal: Double? = nil, macroGoalMode: String? = nil, stepGoal: Double? = nil, hydrationGoal: Double? = nil,
                basalMetabolism: Double? = nil, kcalPerStep: Double? = nil, outGoalMode: String? = nil,
                deficitTarget: Double? = nil, goalPlan: EnergyPlan? = nil, mealSlots: [MealSlot]? = nil) {
        self.kcalInGoal = kcalInGoal
        self.autoKcalGoal = autoKcalGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.macroGoalMode = macroGoalMode
        self.stepGoal = stepGoal
        self.hydrationGoal = hydrationGoal
        self.basalMetabolism = basalMetabolism
        self.kcalPerStep = kcalPerStep
        self.outGoalMode = outGoalMode
        self.deficitTarget = deficitTarget
        self.goalPlan = goalPlan
        self.mealSlots = mealSlots
    }

    private enum CodingKeys: String, CodingKey {
        case kcalInGoal, autoKcalGoal, proteinGoal, carbsGoal, fatGoal, macroGoalMode, stepGoal, hydrationGoal
        case basalMetabolism, kcalPerStep, outGoalMode, deficitTarget, goalPlan, mealSlots
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kcalInGoal = c.lenientDouble(.kcalInGoal)
        autoKcalGoal = c.lenientBool(.autoKcalGoal)
        proteinGoal = c.lenientDouble(.proteinGoal)
        carbsGoal = c.lenientDouble(.carbsGoal)
        fatGoal = c.lenientDouble(.fatGoal)
        macroGoalMode = c.lenientString(.macroGoalMode)
        stepGoal = c.lenientDouble(.stepGoal)
        hydrationGoal = c.lenientDouble(.hydrationGoal)
        basalMetabolism = c.lenientDouble(.basalMetabolism)
        kcalPerStep = c.lenientDouble(.kcalPerStep)
        outGoalMode = c.lenientString(.outGoalMode)
        deficitTarget = c.lenientDouble(.deficitTarget)
        goalPlan = c.lenient(EnergyPlan.self, .goalPlan)
        mealSlots = c.lenient(LenientList<MealSlot>.self, .mealSlots)?.items
    }

    /// Les moments de repas, avec un repli sur les quatre classiques si le serveur n'en donne pas.
    public var resolvedMealSlots: [MealSlot] {
        if let mealSlots, !mealSlots.isEmpty { return mealSlots }
        return ["breakfast", "lunch", "dinner", "snack"].map { MealSlot(key: $0) }
    }
}

/// Corps de `PATCH /settings` : seuls les champs non nuls partent.
/// Pour changer le cap (kcal, macros, rythme), préférer `Endpoints.saveGoalPlan`.
public struct SettingsPatch: Encodable, Equatable, Sendable {
    public var kcalInGoal: Double?
    public var autoKcalGoal: Bool?
    public var proteinGoal: Double?
    public var carbsGoal: Double?
    public var fatGoal: Double?
    public var macroGoalMode: String?
    public var stepGoal: Double?
    public var hydrationGoal: Double?
    public var basalMetabolism: Double?
    public var kcalPerStep: Double?
    public var outGoalMode: String?
    public var deficitTarget: Double?
    /// Fusionné clé par clé : `EnergyPlan(kcalInMode: "fixed")` ne remet pas les autres à zéro.
    public var goalPlan: EnergyPlan?
    public var mealSlots: [MealSlot]?

    public init(kcalInGoal: Double? = nil, autoKcalGoal: Bool? = nil, proteinGoal: Double? = nil, carbsGoal: Double? = nil,
                fatGoal: Double? = nil, macroGoalMode: String? = nil, stepGoal: Double? = nil, hydrationGoal: Double? = nil,
                basalMetabolism: Double? = nil, kcalPerStep: Double? = nil, outGoalMode: String? = nil,
                deficitTarget: Double? = nil, goalPlan: EnergyPlan? = nil, mealSlots: [MealSlot]? = nil) {
        self.kcalInGoal = kcalInGoal
        self.autoKcalGoal = autoKcalGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.macroGoalMode = macroGoalMode
        self.stepGoal = stepGoal
        self.hydrationGoal = hydrationGoal
        self.basalMetabolism = basalMetabolism
        self.kcalPerStep = kcalPerStep
        self.outGoalMode = outGoalMode
        self.deficitTarget = deficitTarget
        self.goalPlan = goalPlan
        self.mealSlots = mealSlots
    }
}

/// Les objectifs en vigueur à partir d'une date (`GET /goal-history`).
public struct GoalHistoryEntry: Decodable, Equatable, Sendable {
    public var effectiveFrom: String
    public var goals: UserSettings

    public var effectiveDay: DayKey? { DayKey(effectiveFrom) }

    private enum CodingKeys: String, CodingKey { case effectiveFrom, goals }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let from = c.lenientString(.effectiveFrom) else {
            throw DecodingError.keyNotFound(CodingKeys.effectiveFrom, .init(codingPath: c.codingPath, debugDescription: "effectiveFrom manquant"))
        }
        // L'horodatage complet est accepté : on garde le jour.
        effectiveFrom = String(from.prefix(10))
        goals = c.lenient(UserSettings.self, .goals) ?? UserSettings()
    }
}

/// `GET /goal-history` : du plus ancien au plus récent.
public struct GoalHistory: Decodable, Equatable, Sendable {
    public var history: [GoalHistoryEntry]

    public init(from decoder: Decoder) throws {
        history = try LenientList<GoalHistoryEntry>(from: decoder).items
    }

    /// Les objectifs en vigueur un jour donné (le dernier changement daté de ce jour ou avant).
    /// C'est une recherche dans l'historique rendu par le serveur, pas un recalcul.
    public func goals(on day: DayKey) -> UserSettings? {
        history
            .compactMap { entry in entry.effectiveDay.map { ($0, entry.goals) } }
            .filter { $0.0 <= day }
            .max { $0.0 < $1.0 }?
            .1
    }
}

/// `GET /hydration-goal` (litres).
public struct HydrationGoal: Decodable, Equatable, Sendable {
    public var goal: Double?

    private enum CodingKeys: String, CodingKey { case goal }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goal = c.lenientDouble(.goal)
    }
}

// MARK: - Plan d'objectif

public enum CalorieMode: String, Codable, Sendable { case auto, manual }

/// Le brouillon de plan envoyé à `POST /goal-plan/preview` et `POST /goal-plan`. Il est PARTIEL :
/// le serveur le pose sur le plan enregistré, bloc par bloc, champ par champ.
public struct GoalPlanDraft: Encodable, Equatable, Sendable {
    public struct Body: Encodable, Equatable, Sendable {
        public var sex: Sex?
        public var birthDate: DayKey?
        public var heightCm: Double?
        public var currentWeightKg: Double?
        public var activityLevel: ActivityLevel?
        public var trainingDaysPerWeek: Int?
        public var bodyFatPercent: Double?

        public init(sex: Sex? = nil, birthDate: DayKey? = nil, heightCm: Double? = nil, currentWeightKg: Double? = nil,
                    activityLevel: ActivityLevel? = nil, trainingDaysPerWeek: Int? = nil, bodyFatPercent: Double? = nil) {
            self.sex = sex
            self.birthDate = birthDate
            self.heightCm = heightCm
            self.currentWeightKg = currentWeightKg
            self.activityLevel = activityLevel
            self.trainingDaysPerWeek = trainingDaysPerWeek
            self.bodyFatPercent = bodyFatPercent
        }
    }

    public struct Pace: Encodable, Equatable, Sendable {
        public enum Mode: String, Encodable, Sendable { case weekly, date, kcal }
        public var mode: Mode
        public var weeklyKg: Double?
        public var targetDate: DayKey?
        public var dailyKcal: Double?

        public init(mode: Mode, weeklyKg: Double? = nil, targetDate: DayKey? = nil, dailyKcal: Double? = nil) {
            self.mode = mode
            self.weeklyKg = weeklyKg
            self.targetDate = targetDate
            self.dailyKcal = dailyKcal
        }
    }

    public struct Macros: Encodable, Equatable, Sendable {
        public var macroGoalMode: String?
        public var proteinPct: Double?
        public var carbsPct: Double?
        public var fatPct: Double?
        public var proteinGoal: Double?
        public var carbsGoal: Double?
        public var fatGoal: Double?

        public init(macroGoalMode: String? = nil, proteinPct: Double? = nil, carbsPct: Double? = nil, fatPct: Double? = nil,
                    proteinGoal: Double? = nil, carbsGoal: Double? = nil, fatGoal: Double? = nil) {
            self.macroGoalMode = macroGoalMode
            self.proteinPct = proteinPct
            self.carbsPct = carbsPct
            self.fatPct = fatPct
            self.proteinGoal = proteinGoal
            self.carbsGoal = carbsGoal
            self.fatGoal = fatGoal
        }
    }

    public var goalType: GoalType?
    public var targetWeightKg: Double?
    public var body: Body?
    public var pace: Pace?
    public var stepGoal: Int?
    public var secondaryGoal: String?
    public var calorieMode: CalorieMode?
    public var manualKcalIn: Double?
    public var macros: Macros?
    public var energyPlan: EnergyPlan?

    public init(goalType: GoalType? = nil, targetWeightKg: Double? = nil, body: Body? = nil, pace: Pace? = nil,
                stepGoal: Int? = nil, secondaryGoal: String? = nil, calorieMode: CalorieMode? = nil,
                manualKcalIn: Double? = nil, macros: Macros? = nil, energyPlan: EnergyPlan? = nil) {
        self.goalType = goalType
        self.targetWeightKg = targetWeightKg
        self.body = body
        self.pace = pace
        self.stepGoal = stepGoal
        self.secondaryGoal = secondaryGoal
        self.calorieMode = calorieMode
        self.manualKcalIn = manualKcalIn
        self.macros = macros
        self.energyPlan = energyPlan
    }
}

/// Ce que le plan enregistre dans le profil (`save.profile`, `profile` de la réponse de `POST /goal-plan`).
public struct GoalPlanProfileFields: Decodable, Equatable, Sendable {
    public var goalType: String?
    public var targetWeightKg: Double?
    public var targetDate: String?
    public var weeklyTargetKg: Double?

    private enum CodingKeys: String, CodingKey { case goalType, targetWeightKg, targetDate, weeklyTargetKg }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goalType = c.lenientString(.goalType)
        targetWeightKg = c.lenientDouble(.targetWeightKg)
        targetDate = c.lenientString(.targetDate)
        weeklyTargetKg = c.lenientDouble(.weeklyTargetKg)
    }
}

/// `POST /goal-plan/preview` : le plan calculé par le serveur. Aucun de ces chiffres n'est recalculé par l'app.
public struct GoalPlanPreview: Decodable, Equatable, Sendable {
    public struct Pace: Decodable, Equatable, Sendable {
        public var weeklyKg: Double?
        public var dailyKcal: Double?
        /// Le jour d'arrivée au rythme demandé (`targetDate` du serveur).
        public var etaDate: String?
        public var errors: [JSONValue]?
        public var warnings: [String]?

        private enum CodingKeys: String, CodingKey { case weeklyKg, dailyKcal, targetDate, etaDate, errors, warnings }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            weeklyKg = c.lenientDouble(.weeklyKg)
            dailyKcal = c.lenientDouble(.dailyKcal)
            etaDate = c.lenientString(.targetDate) ?? c.lenientString(.etaDate)
            errors = c.lenient([JSONValue].self, .errors)
            warnings = c.lenient([String].self, .warnings)
        }

        public var etaDay: DayKey? { etaDate.flatMap { DayKey(String($0.prefix(10))) } }
    }

    public struct Targets: Decodable, Equatable, Sendable {
        public var kcalInGoal: Double?
        public var proteinGoal: Double?
        public var carbsGoal: Double?
        public var fatGoal: Double?

        private enum CodingKeys: String, CodingKey { case kcalInGoal, proteinGoal, carbsGoal, fatGoal }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kcalInGoal = c.lenientDouble(.kcalInGoal)
            proteinGoal = c.lenientDouble(.proteinGoal)
            carbsGoal = c.lenientDouble(.carbsGoal)
            fatGoal = c.lenientDouble(.fatGoal)
        }
    }

    /// La dépense, terme à terme (`plan.energy`).
    public struct Energy: Decodable, Equatable, Sendable {
        public var bmr: Double?
        /// Le poste et les petits gestes ensemble.
        public var dailyMovement: Double?
        public var jobKcal: Double?
        public var gesturesKcal: Double?
        public var stepGoal: Double?
        public var stepsKcal: Double?
        public var sessionsPerWeek: Double?
        public var kcalPerSession: Double?
        /// Les séances lissées sur 7 jours.
        public var sessionsKcal: Double?
        public var activeKcal: Double?
        public var measuredAdjustment: Double?
        /// Niveau Facile : toute l'activité d'un bloc.
        public var napKcal: Double?

        private enum CodingKeys: String, CodingKey {
            case bmr, dailyMovement, jobKcal, gesturesKcal, stepGoal, stepsKcal, sessionsPerWeek, kcalPerSession
            case sessionsKcal, activeKcal, measuredAdjustment, napKcal
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bmr = c.lenientDouble(.bmr)
            dailyMovement = c.lenientDouble(.dailyMovement)
            jobKcal = c.lenientDouble(.jobKcal)
            gesturesKcal = c.lenientDouble(.gesturesKcal)
            stepGoal = c.lenientDouble(.stepGoal)
            stepsKcal = c.lenientDouble(.stepsKcal)
            sessionsPerWeek = c.lenientDouble(.sessionsPerWeek)
            kcalPerSession = c.lenientDouble(.kcalPerSession)
            sessionsKcal = c.lenientDouble(.sessionsKcal)
            activeKcal = c.lenientDouble(.activeKcal)
            measuredAdjustment = c.lenientDouble(.measuredAdjustment)
            napKcal = c.lenientDouble(.napKcal)
        }
    }

    public struct Plan: Decodable, Equatable, Sendable {
        public var kcalInGoal: Double?
        public var tdee: Double?
        public var settingsPatch: Targets?
        public var energy: Energy?
        /// La digestion de l'apport visé, déjà dans `tdee`.
        public var tef: Double?
        /// Le rythme et l'arrivée que l'apport retenu donne vraiment.
        public var effectiveWeeklyKg: Double?
        public var effectiveTargetDate: String?
        /// Le plancher d'un apport fixé à la main, pour cette personne.
        public var minManualKcalIn: Double?
        public var warnings: [String]?

        private enum CodingKeys: String, CodingKey {
            case kcalInGoal, tdee, settingsPatch, energy, tef, effectiveWeeklyKg, effectiveTargetDate, minManualKcalIn, warnings
        }

        public var effectiveTargetDay: DayKey? { effectiveTargetDate.flatMap { DayKey(String($0.prefix(10))) } }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kcalInGoal = c.lenientDouble(.kcalInGoal)
            tdee = c.lenientDouble(.tdee)
            settingsPatch = c.lenient(Targets.self, .settingsPatch)
            energy = c.lenient(Energy.self, .energy)
            tef = c.lenientDouble(.tef)
            effectiveWeeklyKg = c.lenientDouble(.effectiveWeeklyKg)
            effectiveTargetDate = c.lenientString(.effectiveTargetDate)
            minManualKcalIn = c.lenientDouble(.minManualKcalIn)
            warnings = c.lenient([String].self, .warnings)
        }
    }

    /// Ce que l'enregistrement écrirait (`save`).
    public struct Save: Decodable, Equatable, Sendable {
        public var profile: GoalPlanProfileFields?
        public var settings: UserSettings?
    }

    public var today: String?
    public let canSave: Bool
    /// Ce qui bloque l'enregistrement, par sujet (body, pace, steps, calories, energy, sessions, macros, nap).
    public var issues: [String: JSONValue]?
    public var pace: Pace?
    public var plan: Plan?
    public var save: Save?

    private enum CodingKeys: String, CodingKey { case today, canSave, issues, pace, plan, save }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        today = c.lenientString(.today)
        canSave = c.lenientBool(.canSave) ?? false
        issues = c.lenient([String: JSONValue].self, .issues)
        pace = c.lenient(Pace.self, .pace)
        plan = c.lenient(Plan.self, .plan)
        save = c.lenient(Save.self, .save)
    }

    /// Les messages lisibles d'un sujet, quelle que soit leur forme (texte, liste, objets avec `message`).
    public func issueMessages() -> [(subject: String, message: String)] {
        (issues ?? [:]).sorted { $0.key < $1.key }.flatMap { subject, value in
            Self.messages(in: value).map { (subject, $0) }
        }
    }

    /// Les sujets qui bloquent l'enregistrement.
    public var issueSubjects: [String] {
        (issues ?? [:]).filter { !Self.messages(in: $0.value).isEmpty || $0.value != .null }.keys.sorted()
    }

    static func messages(in value: JSONValue) -> [String] {
        switch value {
        case .string(let text): return [text]
        case .array(let values): return values.flatMap(messages(in:))
        case .object(let object):
            if case .string(let text)? = object["message"] { return [text] }
            return object.keys.sorted().flatMap { messages(in: object[$0]!) }
        case .number, .bool, .null: return []
        }
    }
}

/// Réponse de `POST /goal-plan` : profil et réglages enregistrés ensemble.
public struct GoalPlanSaveResult: Decodable, Equatable, Sendable {
    public var profile: GoalPlanProfileFields?
    public var settings: UserSettings?
    public var pace: GoalPlanPreview.Pace?
    public var plan: GoalPlanPreview.Plan?
}

/// Réponse de `POST /goal-plan/refresh` : seuls les champs qui changent.
public struct GoalPlanRefreshResult: Decodable, Equatable, Sendable {
    public var changed: [String]
    /// Le patch appliqué (ou qui le serait, en `dryRun`) : une partie des réglages.
    public var patch: UserSettings?
    public var applied: Bool?
    public var settings: UserSettings?

    private enum CodingKeys: String, CodingKey { case changed, patch, applied, settings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        changed = c.lenient([String].self, .changed) ?? []
        patch = c.lenient(UserSettings.self, .patch)
        applied = c.lenientBool(.applied)
        settings = c.lenient(UserSettings.self, .settings)
    }

    /// Vrai quand le plan était déjà à jour.
    public var isUpToDate: Bool { changed.isEmpty }
}
