import Foundation

/// Ce que les widgets affichent, déposé par l'app dans le groupe d'apps. Aucune valeur n'est recalculée :
/// tout vient de `/days/:date` (restes, objectifs, statuts) tel que l'API le donne.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Ce que le widget propose de faire maintenant.
    public enum NextAction: String, Codable, Equatable, Sendable {
        case resumeWorkout
        case weighIn
        case drinkWater
        case logMeal
        case allSet

        public var link: DeepLink {
            switch self {
            case .resumeWorkout: return .resumeWorkout
            case .weighIn: return .weight
            case .drinkWater: return .water(milliliters: nil)
            case .logMeal: return .meal(slotKey: nil, query: nil)
            case .allSet: return .today
            }
        }
    }

    public static let currentVersion = 1

    public var version: Int
    public var day: DayKey
    /// L'identifiant du fuseau du profil : le widget en déduit si l'instantané est d'aujourd'hui.
    public var timeZoneID: String
    public var generatedAt: Date

    /// Apport du jour (kcal) et objectif du jour (bonus compris), tels que l'API les donne.
    public var kcalIn: Double?
    public var kcalGoal: Double?
    /// Reste à manger selon l'API (`status.kcalIn.remaining`).
    public var kcalRemaining: Double?
    public var kcalStatus: String?
    /// Eau (L).
    public var waterLiters: Double?
    public var waterGoalLiters: Double?
    public var waterRemainingLiters: Double?
    public var steps: Double?
    public var stepsGoal: Double?
    public var proteinGrams: Double?
    public var proteinGoalGrams: Double?
    public var carbsGrams: Double?
    public var carbsGoalGrams: Double?
    public var fatGrams: Double?
    public var fatGoalGrams: Double?
    public var weightKg: Double?
    /// Nom de la séance en cours, s'il y en a une.
    public var liveWorkoutName: String?
    public var nextAction: NextAction
    /// Vrai quand le widget a commencé la journée seul, avant toute lecture du serveur (voir `displayed(at:)`).
    public var startedLocally: Bool?

    public init(day: DayKey, timeZoneID: String, generatedAt: Date, nextAction: NextAction = .allSet) {
        version = Self.currentVersion
        self.day = day
        self.timeZoneID = timeZoneID
        self.generatedAt = generatedAt
        self.nextAction = nextAction
    }

    /// Construit l'instantané depuis la journée calculée par l'API.
    /// `hour` : l'heure locale de l'utilisateur (pour la prochaine action).
    public init(summary: DaySummary, fallbackDay: DayKey, timeZone: TimeZone, now: Date, hour: Int,
                liveWorkoutName: String? = nil) {
        self.init(day: summary.day ?? fallbackDay, timeZoneID: timeZone.identifier, generatedAt: now)
        kcalIn = summary.energy?.kcalIn ?? summary.entry?.kcalIn
        kcalGoal = summary.goals?.kcalIn
        kcalRemaining = summary.status?.kcalIn?.remaining
        kcalStatus = summary.status?.kcalIn?.status
        waterLiters = summary.entry?.water
        waterGoalLiters = summary.goals?.hydration
        waterRemainingLiters = summary.waterRemaining()
        // La base garde 0 pour « rien de mesuré » : ni « 0 pas » ni « 0 kg » sur l'écran d'accueil.
        steps = MeasuredValues.present(summary.entry?.steps)
        stepsGoal = summary.goals?.steps
        proteinGrams = summary.entry?.p
        proteinGoalGrams = summary.goals?.macros?.proteinGoal
        carbsGrams = summary.entry?.c
        carbsGoalGrams = summary.goals?.macros?.carbsGoal
        fatGrams = summary.entry?.f
        fatGoalGrams = summary.goals?.macros?.fatGoal
        weightKg = MeasuredValues.present(summary.entry?.weight)
        self.liveWorkoutName = liveWorkoutName
        nextAction = Self.nextAction(liveWorkout: liveWorkoutName != nil, weighedIn: weightKg != nil,
                                     waterRemaining: waterRemainingLiters, hydrationStatus: summary.status?.hydration?.status,
                                     kcalStatus: kcalStatus, hour: hour)
    }

    /// Règle d'affichage (pas un calcul de l'API) : séance en cours, puis pesée du matin,
    /// puis repas aux heures de repas, puis eau tant que l'API dit qu'il en manque.
    static func nextAction(liveWorkout: Bool, weighedIn: Bool, waterRemaining: Double?, hydrationStatus: String?,
                           kcalStatus: String?, hour: Int) -> NextAction {
        if liveWorkout { return .resumeWorkout }
        if !weighedIn && (5..<11).contains(hour) { return .weighIn }
        let mealTime = (7..<10).contains(hour) || (11..<14).contains(hour) || (18..<21).contains(hour)
        let kcalDone = kcalStatus == "on_target" || kcalStatus == "over"
        if mealTime && !kcalDone { return .logMeal }
        let waterDone = hydrationStatus == "on_target" || hydrationStatus == "over"
        if !waterDone, (waterRemaining ?? 0) > 0 { return .drinkWater }
        if !kcalDone && (6..<22).contains(hour) { return .logMeal }
        return .allSet
    }

    /// Affichage optimiste : de l'eau ajoutée depuis le widget alors que l'envoi attend le réseau.
    /// Seule la quantité bue change ; les restes et statuts restent ceux de l'API jusqu'à la prochaine lecture.
    public func addingPendingWater(liters: Double, at date: Date) -> WidgetSnapshot {
        guard liters > 0, isCurrent(at: date) else { return self }
        var copy = self
        copy.waterLiters = (waterLiters ?? 0) + liters
        copy.generatedAt = date
        return copy
    }

    /// La journée a commencé, mais l'app ne l'a pas encore lue : rien de noté, et l'objectif de calories inconnu.
    public var isNewDay: Bool { startedLocally == true }

    /// Ce qu'un widget montre à cette heure. L'instantané du jour tel quel ; celui d'un autre jour laisse place à une
    /// journée vierge : rien de noté, les objectifs d'eau, de pas et de macros gardés. Pas celui des calories :
    /// il porte le bonus d'activité de la veille, seul le serveur connaît celui du jour.
    public func displayed(at date: Date) -> WidgetSnapshot {
        guard !isCurrent(at: date) else { return self }
        let zone = TimeZone(identifier: timeZoneID) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var fresh = WidgetSnapshot(day: DayKey(date: date, timeZone: zone), timeZoneID: timeZoneID, generatedAt: date)
        fresh.startedLocally = true
        fresh.waterGoalLiters = waterGoalLiters
        fresh.waterRemainingLiters = waterGoalLiters
        fresh.stepsGoal = stepsGoal
        fresh.proteinGoalGrams = proteinGoalGrams
        fresh.carbsGoalGrams = carbsGoalGrams
        fresh.fatGoalGrams = fatGoalGrams
        fresh.liveWorkoutName = liveWorkoutName
        fresh.nextAction = Self.nextAction(liveWorkout: liveWorkoutName != nil, weighedIn: false, waterRemaining: waterGoalLiters,
                                           hydrationStatus: nil, kcalStatus: nil, hour: calendar.component(.hour, from: date))
        return fresh
    }

    /// Les heures où la prochaine action d'une journée vierge change (voir `nextAction`).
    public static let newDayHours = [0, 5, 11, 14]

    /// Les prochains moments (24 h) où l'affichage change tout seul : minuit, puis les heures de `newDayHours`.
    public func changes(after now: Date) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        let today = calendar.startOfDay(for: now)
        return [0, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .flatMap { day in Self.newDayHours.compactMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day) } }
            .filter { $0 > now && $0 <= now.addingTimeInterval(24 * 3_600) && !isCurrent(at: $0) }
    }

    /// Faut-il remplacer `existing` par une nouvelle lecture ? Une lecture du cache (hors ligne) ne remplace
    /// pas un instantané du même jour : il peut contenir un ajout optimiste plus récent que le cache.
    public static func shouldReplace(_ existing: WidgetSnapshot?, withStaleRead isStale: Bool, day: DayKey) -> Bool {
        guard isStale, let existing else { return true }
        return existing.day != day
    }

    /// Vrai si l'instantané parle d'aujourd'hui (dans le fuseau du profil).
    public func isCurrent(at date: Date) -> Bool {
        let zone = TimeZone(identifier: timeZoneID) ?? .current
        return day == DayKey(date: date, timeZone: zone)
    }

    /// Part de l'objectif atteinte (0…1), pour une jauge ; nil sans objectif.
    public static func fraction(_ value: Double?, of goal: Double?) -> Double? {
        guard let goal, goal > 0 else { return nil }
        return min(max((value ?? 0) / goal, 0), 1)
    }
}

/// Lecture et écriture de l'instantané dans un dossier (le conteneur du groupe d'apps).
public struct WidgetSnapshotStore: Sendable {
    public static let fileName = "widget-snapshot.json"
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var url: URL { directory.appendingPathComponent(Self.fileName) }

    public func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? Self.decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.version == WidgetSnapshot.currentVersion else { return nil }
        return snapshot
    }

    public func save(_ snapshot: WidgetSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    /// Efface l'instantané (déconnexion, suppression du compte).
    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Ce qu'il reste à faire aujourd'hui, pour la réponse de Siri (« que me reste-t-il ? »).
/// Les restes sont ceux de l'API ; rien n'est recalculé.
public struct RemainingToday: Equatable, Sendable {
    public var kcal: Double?
    public var waterLiters: Double?
    public var steps: Double?

    public init(summary: DaySummary) {
        kcal = summary.status?.kcalIn?.remaining
        waterLiters = summary.waterRemaining()
        steps = summary.stepsRemaining
    }

    public init(kcal: Double?, waterLiters: Double?, steps: Double?) {
        self.kcal = kcal
        self.waterLiters = waterLiters
        self.steps = steps
    }

    public var isEmpty: Bool { kcal == nil && waterLiters == nil && steps == nil }
}
