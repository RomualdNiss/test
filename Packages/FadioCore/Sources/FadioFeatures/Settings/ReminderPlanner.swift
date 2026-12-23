import Foundation

/// Un moment de rappel dont l'heure se règle.
public enum ReminderSlot: String, CaseIterable, Codable, Sendable {
    case weighIn, lunch, water, workout, dinner, evening

    /// Minutes depuis minuit ; mêmes heures que l'app web.
    public var defaultMinutes: Int {
        switch self {
        case .weighIn: return 8 * 60
        case .lunch: return 13 * 60 + 30
        case .water: return 15 * 60
        case .workout: return 18 * 60
        case .dinner: return 20 * 60 + 30
        case .evening: return 21 * 60
        }
    }

    /// L'interrupteur qui commande ce moment.
    public var kind: ReminderKind {
        switch self {
        case .weighIn: return .weighIn
        case .lunch, .dinner: return .meals
        case .water: return .water
        case .workout: return .workout
        case .evening: return .evening
        }
    }
}

/// Ce que l'app sait de la journée, pour ne pas rappeler ce qui est déjà fait.
public struct ReminderFacts: Equatable, Sendable {
    public var today: DayKey
    public var waterLiters: Double?
    public var waterGoalLiters: Double?
    public var hasLunch: Bool
    public var hasDinner: Bool
    public var didWorkoutToday: Bool
    /// La séance que l'app propose aujourd'hui.
    public var workoutName: String?
    public var lastWeighIn: DayKey?
    /// Une séance tourne : pas de rappel par-dessus.
    public var isTraining: Bool

    public init(today: DayKey, waterLiters: Double? = nil, waterGoalLiters: Double? = nil, hasLunch: Bool = false,
                hasDinner: Bool = false, didWorkoutToday: Bool = false, workoutName: String? = nil,
                lastWeighIn: DayKey? = nil, isTraining: Bool = false) {
        self.today = today
        self.waterLiters = waterLiters
        self.waterGoalLiters = waterGoalLiters
        self.hasLunch = hasLunch
        self.hasDinner = hasDinner
        self.didWorkoutToday = didWorkoutToday
        self.workoutName = workoutName
        self.lastWeighIn = lastWeighIn
        self.isTraining = isTraining
    }
}

/// Un rappel à programmer.
public struct PlannedReminder: Equatable, Identifiable, Sendable {
    public enum Message: Equatable, Sendable {
        case weighIn
        case lunch
        case dinner
        case water
        case workout(name: String?)
        case evening
        case weeklyReport
    }

    public var message: Message
    public var day: DayKey
    /// Minutes depuis minuit, dans le fuseau du profil.
    public var minutes: Int

    public init(message: Message, day: DayKey, minutes: Int) {
        self.message = message
        self.day = day
        self.minutes = minutes
    }

    public static let idPrefix = "fadio-reminder-"
    public var id: String { Self.idPrefix + key + "-" + day.rawValue }

    private var key: String {
        switch message {
        case .weighIn: return "weighIn"
        case .lunch: return "lunch"
        case .dinner: return "dinner"
        case .water: return "water"
        case .workout: return "workout"
        case .evening: return "evening"
        case .weeklyReport: return "weekly"
        }
    }

    /// Ce que toucher le rappel ouvre.
    public var link: DeepLink {
        switch message {
        case .weighIn: return .weight
        case .lunch: return .meal(slotKey: "lunch", query: nil)
        case .dinner: return .meal(slotKey: "dinner", query: nil)
        case .water: return .water(milliliters: nil)
        case .workout: return .training
        case .evening: return .screen(.evening)
        case .weeklyReport: return .insight
        }
    }

    public func fireDate(in timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                  hour: minutes / 60, minute: minutes % 60))
    }
}

/// Décide des rappels de la semaine à venir. L'app les reprogramme à chaque changement : ceux d'aujourd'hui tiennent
/// compte de ce qui est déjà noté, ceux des jours suivants partent si l'app n'est pas rouverte d'ici là.
public enum ReminderPlanner {
    /// Sept jours : au-delà, une app jamais rouverte se tait. Loin des 64 rappels qu'iOS garde.
    public static let horizonDays = 7
    /// Le bilan de la semaine : le lundi à 8 h 30.
    public static let weeklyReportMinutes = 8 * 60 + 30
    /// Une pesée tous les trois jours suffit à la courbe.
    public static let weighInEveryDays = 3
    /// Les heures calmes : de 22 h à 8 h. Un rappel réglé dedans est ramené au bord le plus proche.
    public static let quietStart = 22 * 60
    public static let quietEnd = 8 * 60

    /// Assez bu pour ne pas être relancé : les trois quarts de l'objectif.
    public static func hasDrunkEnough(liters: Double?, goal: Double?) -> Bool {
        guard let liters, let goal, goal > 0 else { return false }
        return liters >= goal * 0.75
    }

    /// `serverSendsReports` : le bilan de la semaine arrive déjà par le serveur.
    public static func plan(settings: ReminderSettings, vacation: VacationSettings = .init(), facts: ReminderFacts,
                            serverSendsReports: Bool = false, now: Date, timeZone: TimeZone) -> [PlannedReminder] {
        var result: [PlannedReminder] = []
        var lastWeighIn = facts.lastWeighIn
        for offset in 0..<horizonDays {
            let day = facts.today.adding(days: offset)
            guard VacationRules.state(vacation, today: day) != .active else { continue }
            let isToday = offset == 0
            let weekday = isoWeekday(day)

            func add(_ message: PlannedReminder.Message, at minutes: Int) -> Bool {
                let reminder = PlannedReminder(message: message, day: day, minutes: settings.quietHours ? awake(minutes) : minutes)
                guard let date = reminder.fireDate(in: timeZone), date > now else { return false }
                // Une séance tourne : on ne dérange pas dans les deux heures qui viennent.
                if facts.isTraining, date.timeIntervalSince(now) < 2 * 3600 { return false }
                result.append(reminder)
                return true
            }

            if settings.isOn(.weighIn), lastWeighIn.map({ DayMath.days(from: $0, to: day) >= weighInEveryDays }) ?? true,
               add(.weighIn, at: settings.minutes(for: .weighIn)) {
                lastWeighIn = day
            }
            if settings.isOn(.reports), !serverSendsReports, weekday == 1 { _ = add(.weeklyReport, at: weeklyReportMinutes) }
            if settings.isOn(.meals) {
                if !(isToday && facts.hasLunch) { _ = add(.lunch, at: settings.minutes(for: .lunch)) }
                if !(isToday && facts.hasDinner) { _ = add(.dinner, at: settings.minutes(for: .dinner)) }
            }
            if settings.isOn(.water), !(isToday && hasDrunkEnough(liters: facts.waterLiters, goal: facts.waterGoalLiters)) {
                _ = add(.water, at: settings.minutes(for: .water))
            }
            if settings.isOn(.workout), settings.workoutDays.contains(weekday),
               !(isToday && (facts.didWorkoutToday || facts.isTraining)) {
                _ = add(.workout(name: isToday ? facts.workoutName : nil), at: settings.minutes(for: .workout))
            }
            if settings.isOn(.evening) { _ = add(.evening, at: settings.minutes(for: .evening)) }
        }
        return result
    }

    /// 1 = lundi … 7 = dimanche.
    public static func isoWeekday(_ day: DayKey) -> Int { DayMath.days(from: day.weekStart, to: day) + 1 }

    static func awake(_ minutes: Int) -> Int {
        if minutes < quietEnd { return quietEnd }
        if minutes >= quietStart { return quietStart - 15 }
        return minutes
    }
}
