import Foundation

// Les modèles sont tolérants : tout champ absent est `nil`, pour qu'un ajout côté serveur
// ne casse jamais l'app. Les nombres sont en `Double` (l'API peut rendre 9400 ou 9400.0).

public enum Sex: String, Codable, CaseIterable, Sendable { case male, female, other, unknown }
public enum GoalType: String, Codable, CaseIterable, Sendable { case lose, maintain, gain }
public enum ActivityLevel: String, Codable, CaseIterable, Sendable { case sedentary, light, moderate, active, athlete }

/// `GET /users/me`
public struct UserProfile: Decodable, Equatable, Sendable {
    public let id: String
    public var username: String?
    public var displayName: String?
    public var sex: String?
    public var birthDate: String?
    public var heightCm: Double?
    public var currentWeightKg: Double?
    public var goalType: String?
    public var targetWeightKg: Double?
    public var weeklyTargetKg: Double?
    public var activityLevel: String?
    public var trainingDaysPerWeek: Int?
    public var timezone: String?
    public var units: String?
    public var language: String?
    public var onboardingCompleted: Bool?

    public var sexValue: Sex? { sex.flatMap(Sex.init(rawValue:)) }
    public var goalTypeValue: GoalType? { goalType.flatMap(GoalType.init(rawValue:)) }
    public var activityLevelValue: ActivityLevel? { activityLevel.flatMap(ActivityLevel.init(rawValue:)) }
    public var birthDay: DayKey? { birthDate.flatMap(DayKey.init) }
    /// Le fuseau du profil : c'est lui qui définit « aujourd'hui ».
    public var timeZone: TimeZone { timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Paris")! }
}

/// Corps de `PATCH /users/me` et de `POST /onboarding/complete` : seuls les champs non nuls partent.
public struct ProfilePatch: Encodable, Equatable, Sendable {
    public var displayName: String?
    public var sex: Sex?
    public var birthDate: DayKey?
    public var heightCm: Double?
    public var currentWeightKg: Double?
    public var goalType: GoalType?
    public var targetWeightKg: Double?
    public var activityLevel: ActivityLevel?
    public var trainingDaysPerWeek: Int?
    public var timezone: String?
    public var language: String?

    public init(displayName: String? = nil, sex: Sex? = nil, birthDate: DayKey? = nil, heightCm: Double? = nil,
                currentWeightKg: Double? = nil, goalType: GoalType? = nil, targetWeightKg: Double? = nil,
                activityLevel: ActivityLevel? = nil, trainingDaysPerWeek: Int? = nil, timezone: String? = nil, language: String? = nil) {
        self.displayName = displayName
        self.sex = sex
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.currentWeightKg = currentWeightKg
        self.goalType = goalType
        self.targetWeightKg = targetWeightKg
        self.activityLevel = activityLevel
        self.trainingDaysPerWeek = trainingDaysPerWeek
        self.timezone = timezone
        self.language = language
    }
}

/// `GET /onboarding/status`
public struct OnboardingStatus: Decodable, Equatable, Sendable {
    public let completed: Bool
    public var canComplete: Bool?
    public var missingRequiredFields: [String]?
    public var requiredFields: [String]?
    public var profileCompletionScore: Double?
    public var tutorialCompletedAt: String?

    public var missing: [String] { missingRequiredFields ?? [] }
}

/// Le brouillon de plan envoyé à `POST /goal-plan/preview` et `POST /goal-plan`. Il est PARTIEL :
/// le serveur le pose sur le plan enregistré.
public struct GoalPlanDraft: Encodable, Equatable, Sendable {
    public struct Body: Encodable, Equatable, Sendable {
        public var sex: Sex?
        public var birthDate: DayKey?
        public var heightCm: Double?
        public var currentWeightKg: Double?
        public var activityLevel: ActivityLevel?
        public var trainingDaysPerWeek: Int?

        public init(sex: Sex? = nil, birthDate: DayKey? = nil, heightCm: Double? = nil, currentWeightKg: Double? = nil,
                    activityLevel: ActivityLevel? = nil, trainingDaysPerWeek: Int? = nil) {
            self.sex = sex
            self.birthDate = birthDate
            self.heightCm = heightCm
            self.currentWeightKg = currentWeightKg
            self.activityLevel = activityLevel
            self.trainingDaysPerWeek = trainingDaysPerWeek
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

    public var goalType: GoalType?
    public var targetWeightKg: Double?
    public var body: Body?
    public var pace: Pace?
    public var stepGoal: Int?

    public init(goalType: GoalType? = nil, targetWeightKg: Double? = nil, body: Body? = nil, pace: Pace? = nil, stepGoal: Int? = nil) {
        self.goalType = goalType
        self.targetWeightKg = targetWeightKg
        self.body = body
        self.pace = pace
        self.stepGoal = stepGoal
    }
}

/// `POST /goal-plan/preview` : le plan calculé par le serveur. Aucun de ces chiffres n'est recalculé par l'app.
public struct GoalPlanPreview: Decodable, Equatable, Sendable {
    public struct Pace: Decodable, Equatable, Sendable {
        public var weeklyKg: Double?
        public var dailyKcal: Double?
        public var etaDate: String?
    }

    public struct Targets: Decodable, Equatable, Sendable {
        public var kcalInGoal: Double?
        public var proteinGoal: Double?
        public var carbsGoal: Double?
        public var fatGoal: Double?
    }

    public struct Plan: Decodable, Equatable, Sendable {
        public var kcalInGoal: Double?
        public var tdee: Double?
        public var settingsPatch: Targets?
    }

    public var today: String?
    public let canSave: Bool
    /// Ce qui bloque l'enregistrement, par sujet (body, pace, steps, calories…).
    public var issues: [String: JSONValue]?
    public var pace: Pace?
    public var plan: Plan?

    /// Les messages lisibles d'un sujet, quelle que soit leur forme (texte, liste, objets avec `message`).
    public func issueMessages() -> [(subject: String, message: String)] {
        (issues ?? [:]).sorted { $0.key < $1.key }.flatMap { subject, value in
            Self.messages(in: value).map { (subject, $0) }
        }
    }

    private static func messages(in value: JSONValue) -> [String] {
        switch value {
        case .string(let text): return [text]
        case .array(let values): return values.flatMap(messages(in:))
        case .object(let object):
            if case .string(let text)? = object["message"] { return [text] }
            return object.keys.sorted().flatMap { messages(in: object[$0]!) }
        case .number, .bool, .null: return []
        }
    }

    public static func == (lhs: GoalPlanPreview, rhs: GoalPlanPreview) -> Bool {
        lhs.today == rhs.today && lhs.canSave == rhs.canSave && lhs.issues == rhs.issues && lhs.pace == rhs.pace && lhs.plan == rhs.plan
    }
}

/// `GET /days/:date` : une journée calculée par le serveur avec les objectifs en vigueur ce jour-là.
public struct DaySummary: Decodable, Equatable, Sendable {
    public struct Entry: Decodable, Equatable, Sendable {
        public var id: Double?
        public var date: String?
        public var kcalIn: Double?
        public var kcalOut: Double?
        public var balance: Double?
        public var steps: Double?
        public var water: Double?
        public var weight: Double?
        public var p: Double?
        public var c: Double?
        public var f: Double?
        public var sleepHours: Double?
    }

    public struct Energy: Decodable, Equatable, Sendable {
        public var kcalIn: Double?
        public var tef: Double?
        public var kcalOut: Double?
        public var balance: Double?
        public var activeKcal: Double?
    }

    public struct Goals: Decodable, Equatable, Sendable {
        public struct Macros: Decodable, Equatable, Sendable {
            public var proteinGoal: Double?
            public var carbsGoal: Double?
            public var fatGoal: Double?
        }

        public var kcalIn: Double?
        public var kcalInBase: Double?
        public var kcalInAdaptiveBonus: Double?
        public var kcalInAdaptive: Bool?
        public var macros: Macros?
        public var steps: Double?
        public var hydration: Double?
    }

    public struct Status: Decodable, Equatable, Sendable {
        public struct Item: Decodable, Equatable, Sendable {
            public var status: String?
            public var remaining: Double?
        }

        public var kcalIn: Item?
        public var balance: Item?
    }

    public let date: String
    public var hasEntry: Bool?
    public var entry: Entry?
    public var energy: Energy?
    public var goals: Goals?
    public var status: Status?
}
