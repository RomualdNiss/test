import Foundation
import Observation

// Réglages gardés sur cet iPhone, faute de backend (lot Profil de la refonte) : suivi du cycle,
// mode vacances, rappels. Rien n'est envoyé au serveur ; l'écran le dit (« sur cet iPhone »).

/// Le stockage (UserDefaults par compte dans l'app, mémoire dans les tests).
public protocol DeviceProfileStoring: AnyObject, Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

public final class InMemoryDeviceProfileStore: DeviceProfileStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(for key: String) -> Data? { lock.withLock { values[key] } }
    public func set(_ data: Data?, for key: String) { lock.withLock { values[key] = data } }
}

// MARK: Cycle

public struct CycleSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var lastPeriodStart: DayKey?
    public var cycleLength: Int
    public var periodLength: Int

    public static let cycleRange = 21...40
    public static let periodRange = 2...8

    public init(enabled: Bool = false, lastPeriodStart: DayKey? = nil, cycleLength: Int = 28, periodLength: Int = 5) {
        self.enabled = enabled
        self.lastPeriodStart = lastPeriodStart
        self.cycleLength = cycleLength
        self.periodLength = periodLength
    }
}

public enum CyclePhase: String, CaseIterable, Sendable {
    case menstrual, follicular, ovulation, luteal
}

/// Une phase et sa durée en jours (la frise du cycle).
public struct CyclePhaseSpan: Equatable, Identifiable, Sendable {
    public var phase: CyclePhase
    public var days: Int
    public var id: String { phase.rawValue }
}

public struct CycleStatus: Equatable, Sendable {
    /// Jour du cycle (1 = premier jour des règles).
    public var dayOfCycle: Int
    public var phase: CyclePhase
    /// Début estimé des prochaines règles.
    public var nextPeriod: DayKey
}

public enum CycleRules {
    /// Les phases d'un cycle : règles, folliculaire, ovulation (3 jours autour de J−14), lutéale.
    public static func spans(_ settings: CycleSettings) -> [CyclePhaseSpan] {
        let length = min(max(settings.cycleLength, CycleSettings.cycleRange.lowerBound), CycleSettings.cycleRange.upperBound)
        let period = min(max(settings.periodLength, CycleSettings.periodRange.lowerBound), CycleSettings.periodRange.upperBound)
        let ovulationDay = length - 14
        let ovulationStart = max(ovulationDay - 1, period + 1)
        let ovulationEnd = ovulationDay + 1
        return [
            CyclePhaseSpan(phase: .menstrual, days: period),
            CyclePhaseSpan(phase: .follicular, days: max(ovulationStart - period - 1, 0)),
            CyclePhaseSpan(phase: .ovulation, days: ovulationEnd - ovulationStart + 1),
            CyclePhaseSpan(phase: .luteal, days: max(length - ovulationEnd, 0)),
        ]
    }

    /// Où en est le cycle aujourd'hui ; nil si le suivi est coupé ou sans date de début.
    public static func status(_ settings: CycleSettings, today: DayKey) -> CycleStatus? {
        guard settings.enabled, let start = settings.lastPeriodStart, start <= today else { return nil }
        let length = min(max(settings.cycleLength, CycleSettings.cycleRange.lowerBound), CycleSettings.cycleRange.upperBound)
        let elapsed = DayMath.days(from: start, to: today)
        let dayOfCycle = elapsed % length + 1
        var cursor = 0
        var phase = CyclePhase.luteal
        for span in spans(settings) {
            cursor += span.days
            if dayOfCycle <= cursor {
                phase = span.phase
                break
            }
        }
        let next = start.adding(days: (elapsed / length + 1) * length)
        return CycleStatus(dayOfCycle: dayOfCycle, phase: phase, nextPeriod: next)
    }
}

// MARK: Vacances

public struct VacationSettings: Codable, Equatable, Sendable {
    public var start: DayKey?
    public var end: DayKey?

    public init(start: DayKey? = nil, end: DayKey? = nil) {
        self.start = start
        self.end = end
    }
}

public enum VacationState: String, Equatable, Sendable {
    case off, scheduled, active, past
}

public enum VacationRules {
    public static func state(_ settings: VacationSettings, today: DayKey) -> VacationState {
        guard let start = settings.start, let end = settings.end, start <= end else { return .off }
        if today < start { return .scheduled }
        if today > end { return .past }
        return .active
    }

    /// Une période valable : fin après le début, et pas dans le passé.
    public static func isValid(start: DayKey, end: DayKey, today: DayKey) -> Bool {
        start <= end && end >= today && DayMath.days(from: start, to: end) <= 90
    }
}

// MARK: Rappels

public enum ReminderKind: String, CaseIterable, Codable, Sendable {
    case water, meals, workout, weighIn, evening, reports, friends

    /// Les rappels que l'iPhone programme lui-même ; l'activité des amis vient du serveur.
    public static let local: [ReminderKind] = [.water, .meals, .workout, .weighIn, .evening, .reports]
}

public struct ReminderSettings: Codable, Equatable, Sendable {
    public var enabled: [ReminderKind]
    /// Pas de rappel la nuit (22:00 → 08:00).
    public var quietHours: Bool
    /// Les heures choisies (minutes depuis minuit), par moment ; absent : l'heure par défaut.
    public var times: [String: Int]
    /// Les jours de séance (1 = lundi … 7 = dimanche).
    public var workoutDays: [Int]
    /// L'activité des amis est cochée d'office depuis que le serveur sait l'envoyer. Un réglage enregistré avant,
    /// quand elle était annoncée « bientôt », la reçoit une fois ; un refus fait depuis est respecté.
    private var knowsFriends = true

    public static let defaultWorkoutDays = [1, 2, 3, 4, 5]

    public init(enabled: [ReminderKind] = [.water, .meals, .workout, .reports, .friends], quietHours: Bool = true,
                times: [String: Int] = [:], workoutDays: [Int] = Self.defaultWorkoutDays) {
        self.enabled = enabled
        self.quietHours = quietHours
        self.times = times
        self.workoutDays = workoutDays
    }

    /// Les réglages enregistrés avant l'ajout des heures restent lisibles.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        if let raw = try c.decodeIfPresent([String].self, forKey: .enabled) { enabled = raw.compactMap(ReminderKind.init(rawValue:)) }
        quietHours = try c.decodeIfPresent(Bool.self, forKey: .quietHours) ?? true
        times = try c.decodeIfPresent([String: Int].self, forKey: .times) ?? [:]
        workoutDays = try c.decodeIfPresent([Int].self, forKey: .workoutDays) ?? Self.defaultWorkoutDays
        if try c.decodeIfPresent(Bool.self, forKey: .knowsFriends) != true { set(.friends, on: true) }
    }

    /// Le premier choix, quand l'app demande l'autorisation : les amis, les rappels, ou les deux.
    public mutating func choose(friends: Bool, reminders: Bool) {
        set(.friends, on: friends)
        if !reminders { enabled.removeAll { ReminderKind.local.contains($0) } }
    }

    public func minutes(for slot: ReminderSlot) -> Int {
        guard let minutes = times[slot.rawValue], (0..<24 * 60).contains(minutes) else { return slot.defaultMinutes }
        return minutes
    }

    public mutating func set(_ slot: ReminderSlot, minutes: Int) { times[slot.rawValue] = minutes }

    public mutating func toggleWorkoutDay(_ day: Int) {
        if workoutDays.contains(day) {
            workoutDays.removeAll { $0 == day }
        } else {
            workoutDays = (workoutDays + [day]).sorted()
        }
    }

    public func isOn(_ kind: ReminderKind) -> Bool { enabled.contains(kind) }

    public mutating func set(_ kind: ReminderKind, on: Bool) {
        if on {
            enabled = ReminderKind.allCases.filter { enabled.contains($0) || $0 == kind }
        } else {
            enabled.removeAll { $0 == kind }
        }
    }
}

// MARK: Modèle

/// Les réglages de cet iPhone : lus au lancement, enregistrés à chaque changement.
@MainActor
@Observable
public final class DeviceProfileModel {
    public private(set) var cycle: CycleSettings
    public private(set) var vacation: VacationSettings
    public private(set) var reminders: ReminderSettings
    public private(set) var workoutAlerts: WorkoutAlertPreferences
    /// L'interrupteur général : coupé, l'app n'envoie plus rien, et les choix de chaque sorte restent gardés.
    public private(set) var notificationsOn: Bool
    private let store: DeviceProfileStoring

    public init(store: DeviceProfileStoring) {
        self.store = store
        cycle = Self.read(CycleSettings.self, "cycle", from: store) ?? CycleSettings()
        vacation = Self.read(VacationSettings.self, "vacation", from: store) ?? VacationSettings()
        reminders = Self.read(ReminderSettings.self, "reminders", from: store) ?? ReminderSettings()
        workoutAlerts = Self.read(WorkoutAlertPreferences.self, "workoutAlerts", from: store) ?? WorkoutAlertPreferences()
        notificationsOn = Self.read(Bool.self, "notificationsOn", from: store) ?? true
    }

    /// Les rappels et l'activité des amis réellement actifs : rien quand tout est coupé.
    public var activeReminders: ReminderSettings {
        var active = reminders
        if !notificationsOn { active.enabled = [] }
        return active
    }

    public func update(cycle: CycleSettings) {
        self.cycle = cycle
        write(cycle, "cycle")
    }

    /// Coupe le suivi et efface ce qui était noté (données de santé : rien ne reste).
    public func clearCycle() {
        update(cycle: CycleSettings())
    }

    public func update(vacation: VacationSettings) {
        self.vacation = vacation
        write(vacation, "vacation")
    }

    public func update(reminders: ReminderSettings) {
        self.reminders = reminders
        write(reminders, "reminders")
    }

    public func update(workoutAlerts: WorkoutAlertPreferences) {
        self.workoutAlerts = workoutAlerts
        write(workoutAlerts, "workoutAlerts")
    }

    public func update(notificationsOn: Bool) {
        self.notificationsOn = notificationsOn
        write(notificationsOn, "notificationsOn")
    }

    public func cycleStatus(today: DayKey) -> CycleStatus? { CycleRules.status(cycle, today: today) }
    public func vacationState(today: DayKey) -> VacationState { VacationRules.state(vacation, today: today) }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        store.set(try? JSONCoding.encoder.encode(value), for: key)
    }

    private static func read<T: Decodable>(_ type: T.Type, _ key: String, from store: DeviceProfileStoring) -> T? {
        guard let data = store.data(for: key) else { return nil }
        return try? JSONCoding.decoder.decode(T.self, from: data)
    }
}
