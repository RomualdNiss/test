import Foundation

public enum MeasurementUnits: String, Codable, CaseIterable, Sendable { case metric, imperial }
public enum DateFormatPreference: String, Codable, CaseIterable, Sendable { case dmy, mdy, iso }

/// Un champ que l'API peut rendre en texte ou en liste de textes (ex. `equipment`).
/// Hypothèse : la doc ne précise pas la forme de `equipment` ; on accepte les deux et on renvoie la même.
public enum TextOrList: Codable, Equatable, Hashable, Sendable {
    case text(String)
    case list([String])

    public var values: [String] {
        switch self {
        case .text(let text): return text.isEmpty ? [] : [text]
        case .list(let list): return list
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let list = try? c.decode([String].self) {
            self = .list(list)
        } else {
            self = .text(try c.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .text(let text): try c.encode(text)
        case .list(let list): try c.encode(list)
        }
    }
}

/// `GET /users/me`
public struct UserProfile: Decodable, Equatable, Sendable {
    public let id: String
    public var username: String?
    public var displayName: String?
    public var firstName: String?
    public var lastName: String?
    public var avatarUrl: String?
    public var bio: String?
    public var socialVisibility: String?
    public var sex: String?
    public var birthDate: String?
    public var heightCm: Double?
    public var currentWeightKg: Double?
    /// `"journal"` : le poids suit la dernière pesée ; il ne s'écrit plus par le profil.
    public var currentWeightSource: String?
    public var referenceWeightKg: Double?
    public var bodyFatPercent: Double?
    public var goalType: String?
    public var targetWeightKg: Double?
    public var targetDate: String?
    public var weeklyTargetKg: Double?
    public var activityLevel: String?
    public var trainingDaysPerWeek: Int?
    public var experienceLevel: String?
    public var equipment: TextOrList?
    public var secondaryGoal: String?
    public var timezone: String?
    public var units: String?
    public var language: String?
    public var dateFormat: String?
    public var onboardingCompleted: Bool?

    public var sexValue: Sex? { sex.flatMap(Sex.init(rawValue:)) }
    public var goalTypeValue: GoalType? { goalType.flatMap(GoalType.init(rawValue:)) }
    public var activityLevelValue: ActivityLevel? { activityLevel.flatMap(ActivityLevel.init(rawValue:)) }
    public var socialVisibilityValue: SocialVisibility? { socialVisibility.flatMap(SocialVisibility.init(rawValue:)) }
    public var unitsValue: MeasurementUnits { units.flatMap(MeasurementUnits.init(rawValue:)) ?? .metric }
    public var dateFormatValue: DateFormatPreference? { dateFormat.flatMap(DateFormatPreference.init(rawValue:)) }
    public var birthDay: DayKey? { birthDate.flatMap(DayKey.init) }
    public var targetDay: DayKey? { targetDate.flatMap(DayKey.init) }
    /// Vrai quand le poids du profil suit le journal : il ne faut pas l'écrire par `PATCH /users/me`.
    public var weightFollowsJournal: Bool { currentWeightSource == "journal" }
    /// Le fuseau du profil : c'est lui qui définit « aujourd'hui ».
    public var timeZone: TimeZone { timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Paris")! }

    private enum CodingKeys: String, CodingKey {
        case id, username, displayName, firstName, lastName, avatarUrl, bio, socialVisibility, sex, birthDate
        case heightCm, currentWeightKg, currentWeightSource, referenceWeightKg, bodyFatPercent, goalType
        case targetWeightKg, targetDate, weeklyTargetKg, activityLevel, trainingDaysPerWeek, experienceLevel
        case equipment, secondaryGoal, timezone, units, language, dateFormat, onboardingCompleted
        case avatarUrlSnake = "avatar_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientString(.id) else {
            throw DecodingError.keyNotFound(CodingKeys.id, .init(codingPath: c.codingPath, debugDescription: "Profil sans id"))
        }
        self.id = id
        username = c.lenientString(.username)
        displayName = c.lenientString(.displayName)
        firstName = c.lenientString(.firstName)
        lastName = c.lenientString(.lastName)
        avatarUrl = c.lenientString(.avatarUrl) ?? c.lenientString(.avatarUrlSnake)
        bio = c.lenientString(.bio)
        socialVisibility = c.lenientString(.socialVisibility)
        sex = c.lenientString(.sex)
        birthDate = c.lenientString(.birthDate)
        heightCm = c.lenientDouble(.heightCm)
        currentWeightKg = c.lenientDouble(.currentWeightKg)
        currentWeightSource = c.lenientString(.currentWeightSource)
        referenceWeightKg = c.lenientDouble(.referenceWeightKg)
        bodyFatPercent = c.lenientDouble(.bodyFatPercent)
        goalType = c.lenientString(.goalType)
        targetWeightKg = c.lenientDouble(.targetWeightKg)
        targetDate = c.lenientString(.targetDate)
        weeklyTargetKg = c.lenientDouble(.weeklyTargetKg)
        activityLevel = c.lenientString(.activityLevel)
        trainingDaysPerWeek = c.lenientInt(.trainingDaysPerWeek)
        experienceLevel = c.lenientString(.experienceLevel)
        equipment = c.lenient(TextOrList.self, .equipment)
        secondaryGoal = c.lenientString(.secondaryGoal)
        timezone = c.lenientString(.timezone)
        units = c.lenientString(.units)
        language = c.lenientString(.language)
        dateFormat = c.lenientString(.dateFormat)
        onboardingCompleted = c.lenientBool(.onboardingCompleted)
    }
}

/// Corps de `PATCH /users/me` et de `POST /onboarding/complete` : seuls les champs non nuls partent.
/// Le corps et le cap déplacent la dépense : enchaîner avec `Endpoints.refreshGoalPlan()`.
public struct ProfilePatch: Encodable, Equatable, Sendable {
    public var displayName: String?
    public var sex: Sex?
    public var birthDate: DayKey?
    public var heightCm: Double?
    /// À n'envoyer que si le profil ne suit pas le journal (`UserProfile.weightFollowsJournal`).
    public var currentWeightKg: Double?
    public var goalType: GoalType?
    public var targetWeightKg: Double?
    public var activityLevel: ActivityLevel?
    public var trainingDaysPerWeek: Int?
    public var timezone: String?
    public var language: String?
    public var username: String?
    public var firstName: String?
    public var lastName: String?
    public var avatarUrl: String?
    public var bio: String?
    public var socialVisibility: SocialVisibility?
    public var referenceWeightKg: Double?
    public var bodyFatPercent: Double?
    public var targetDate: DayKey?
    public var weeklyTargetKg: Double?
    public var experienceLevel: String?
    public var equipment: TextOrList?
    public var secondaryGoal: String?
    public var units: MeasurementUnits?
    public var dateFormat: DateFormatPreference?

    public init(displayName: String? = nil, sex: Sex? = nil, birthDate: DayKey? = nil, heightCm: Double? = nil,
                currentWeightKg: Double? = nil, goalType: GoalType? = nil, targetWeightKg: Double? = nil,
                activityLevel: ActivityLevel? = nil, trainingDaysPerWeek: Int? = nil, timezone: String? = nil,
                language: String? = nil, username: String? = nil, firstName: String? = nil, lastName: String? = nil,
                avatarUrl: String? = nil, bio: String? = nil, socialVisibility: SocialVisibility? = nil,
                referenceWeightKg: Double? = nil, bodyFatPercent: Double? = nil, targetDate: DayKey? = nil,
                weeklyTargetKg: Double? = nil, experienceLevel: String? = nil, equipment: TextOrList? = nil,
                secondaryGoal: String? = nil, units: MeasurementUnits? = nil, dateFormat: DateFormatPreference? = nil) {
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
        self.username = username
        self.firstName = firstName
        self.lastName = lastName
        self.avatarUrl = avatarUrl
        self.bio = bio
        self.socialVisibility = socialVisibility
        self.referenceWeightKg = referenceWeightKg
        self.bodyFatPercent = bodyFatPercent
        self.targetDate = targetDate
        self.weeklyTargetKg = weeklyTargetKg
        self.experienceLevel = experienceLevel
        self.equipment = equipment
        self.secondaryGoal = secondaryGoal
        self.units = units
        self.dateFormat = dateFormat
    }

    /// Vrai si le patch ne contient rien.
    public var isEmpty: Bool {
        (try? JSONCoding.encoder.encode(self)).map { $0 == Data("{}".utf8) } ?? true
    }
}

/// `GET /users/username-availability`.
public struct UsernameAvailability: Decodable, Equatable, Sendable {
    public let available: Bool
}

/// `GET /users/me/private` : données chiffrées au repos.
public struct PrivateData: Decodable, Equatable, Sendable {
    public var medicalNotes: String?
    public var openaiApiKey: String?

    public var openaiApiKeyConfigured: Bool?

    /// Vrai si le compte a une clé OpenAI (analyse IA des repas, coach).
    public var hasOpenAIKey: Bool { openaiApiKeyConfigured ?? !(openaiApiKey ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
}

/// Corps de `PATCH /users/me/private`. La clé OpenAI est par compte.
/// Hypothèse : envoyer une chaîne vide efface la clé (non documenté).
public struct PrivateDataPatch: Encodable, Equatable, Sendable {
    public var medicalNotes: String?
    public var openaiApiKey: String?

    public init(medicalNotes: String? = nil, openaiApiKey: String? = nil) {
        self.medicalNotes = medicalNotes
        self.openaiApiKey = openaiApiKey
    }
}

/// `GET /users/:userId/public-profile`. La doc ne donne pas d'exemple : on lit les champs du profil
/// public les plus probables, enveloppés (`{"profile": {…}}`) ou à plat.
public struct PublicProfile: Decodable, Equatable, Sendable {
    public var id: String?
    public var username: String?
    public var displayName: String?
    public var firstName: String?
    public var lastName: String?
    public var avatarUrl: String?
    public var bio: String?
    public var socialVisibility: String?
    /// Lien avec moi, si le serveur le donne (`friends`, `pending`, `none`…).
    public var friendshipStatus: String?
    public var isFriend: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, userId, username, displayName, firstName, lastName, avatarUrl, bio, socialVisibility
        case friendshipStatus, relationship, isFriend
        case avatarUrlSnake = "avatar_url"
    }

    public init(from decoder: Decoder) throws {
        let outer = try decoder.container(keyedBy: LenientKey.self)
        let decoder = outer.contains(LenientKey("profile")) ? try outer.superDecoder(forKey: LenientKey("profile")) : decoder
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? c.lenientString(.userId)
        username = c.lenientString(.username)
        displayName = c.lenientString(.displayName)
        firstName = c.lenientString(.firstName)
        lastName = c.lenientString(.lastName)
        avatarUrl = c.lenientString(.avatarUrl) ?? c.lenientString(.avatarUrlSnake)
        bio = c.lenientString(.bio)
        socialVisibility = c.lenientString(.socialVisibility)
        friendshipStatus = c.lenientString(.friendshipStatus) ?? c.lenientString(.relationship)
        isFriend = c.lenientBool(.isFriend)
    }

    /// Le nom à afficher : nom choisi, sinon prénom + nom, sinon pseudo.
    public var bestName: String? {
        if let displayName, !displayName.isEmpty { return displayName }
        let full = [firstName, lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        if !full.isEmpty { return full }
        return username
    }
}
