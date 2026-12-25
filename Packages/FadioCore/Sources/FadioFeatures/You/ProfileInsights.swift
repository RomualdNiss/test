import Foundation

// Calculs d'AFFICHAGE du profil (lot Profil de la refonte) : calendrier de série, tendance du poids
// lissée sur 7 jours, évolution des mensurations. L'API ne les fournit pas ; on ne recalcule rien
// qu'elle donne (la série en cours vient de `/gamification/summary`).

// MARK: Jours

public enum DayMath {
    /// Le nombre de jours de `from` à `to` (négatif si `to` est avant).
    public static func days(from: DayKey, to: DayKey) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let a = calendar.date(from: DateComponents(year: from.year, month: from.month, day: from.day)),
              let b = calendar.date(from: DateComponents(year: to.year, month: to.month, day: to.day)) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// Le premier jour d'un mois.
    public static func firstDay(of month: MonthKey) -> DayKey {
        DayKey(String(format: "%04d-%02d-01", month.year, month.month)) ?? DayKey(date: Date(), timeZone: .current)
    }

    /// Le dernier jour d'un mois.
    public static func lastDay(of month: MonthKey) -> DayKey {
        var day = firstDay(of: month)
        while MonthKey(day.adding(days: 1)) == month { day = day.adding(days: 1) }
        return day
    }

    /// Le mois d'avant.
    public static func previous(_ month: MonthKey) -> MonthKey {
        MonthKey(firstDay(of: month).adding(days: -1))
    }

    /// Le mois d'après.
    public static func next(_ month: MonthKey) -> MonthKey {
        MonthKey(lastDay(of: month).adding(days: 1))
    }

    /// Les jours d'un mois, du 1er au dernier.
    public static func days(of month: MonthKey) -> [DayKey] {
        var result: [DayKey] = []
        var day = firstDay(of: month)
        while MonthKey(day) == month {
            result.append(day)
            day = day.adding(days: 1)
        }
        return result
    }
}

// MARK: Séances par jour

public enum WorkoutDays {
    /// Le jour d'une séance terminée (date du journal, sinon fin ou début dans le fuseau du profil) ; nil sinon.
    public static func day(of session: WorkoutSession, context: FadioContext) -> DayKey? {
        if let status = session.status, status != WorkoutStatus.completed.rawValue { return nil }
        return session.entryDate.flatMap { DayKey(String($0.prefix(10))) }
            ?? SocialTime.day(session.finishedAt ?? session.completedAt ?? session.startedAt, in: context)
    }

    /// Les séances terminées, rangées par jour.
    public static func byDay(_ sessions: [WorkoutSession], context: FadioContext) -> [DayKey: [WorkoutSession]] {
        var result: [DayKey: [WorkoutSession]] = [:]
        for session in sessions {
            guard let day = day(of: session, context: context) else { continue }
            result[day, default: []].append(session)
        }
        return result
    }
}

// MARK: Journal

public enum EntryContent {
    /// Vrai si la journée porte vraiment quelque chose (une ligne vide laissée par une séance prévue ne compte pas).
    public static func hasContent(_ entry: DayEntry) -> Bool {
        let numbers: [Double?] = [entry.kcalIn, entry.steps, entry.water, entry.weight, entry.sleepHours, entry.sessionDurationMin]
        if numbers.contains(where: { ($0 ?? 0) > 0 }) { return true }
        if !(entry.session ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if !(entry.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return entry.restDay == true || entry.hasMeasurements
    }

    /// Vrai si le journal dit qu'une séance a eu lieu (nom ou durée), sans séance enregistrée.
    public static func hasWorkout(_ entry: DayEntry) -> Bool {
        !(entry.session ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (entry.sessionDurationMin ?? 0) > 0
    }
}

// MARK: Série

/// L'état d'un jour dans le calendrier de série.
public enum StreakDayState: String, Equatable, Sendable {
    /// Une séance faite.
    case workout
    /// Une journée notée (repas, pesée…), sans séance.
    case logged
    /// Un jour de repos prévu : il protège la série.
    case rest
    /// Rien de noté, mais le joker a gardé la série.
    case joker
    /// Rien de noté.
    case empty
    /// Pas encore arrivé.
    case future
}

public struct StreakDay: Equatable, Identifiable, Sendable {
    public var day: DayKey
    public var state: StreakDayState
    public var isToday: Bool
    public var id: String { day.rawValue }
}

public enum StreakCalendar {
    /// Deux semaines du lundi au dimanche : la précédente et la semaine en cours.
    public static func days(entries: [DayEntry], workoutDays: Set<DayKey>, today: DayKey, weekStart: DayKey,
                            jokerDay: DayKey? = nil) -> [StreakDay] {
        var byDay: [DayKey: DayEntry] = [:]
        for entry in entries {
            if let day = entry.day { byDay[day] = entry }
        }
        let first = weekStart.adding(days: -7)
        return (0..<14).map { offset in
            let day = first.adding(days: offset)
            let state: StreakDayState
            if day > today {
                state = .future
            } else if workoutDays.contains(day) || (byDay[day].map(EntryContent.hasWorkout) ?? false) {
                state = .workout
            } else if byDay[day]?.restDay == true {
                state = .rest
            } else if let entry = byDay[day], EntryContent.hasContent(entry) {
                state = .logged
            } else if day == jokerDay {
                state = .joker
            } else {
                state = .empty
            }
            return StreakDay(day: day, state: state, isToday: day == today)
        }
    }
}

// MARK: Joker

/// Le joker de la série. C'est le serveur qui l'applique (`evaluateStreakTransition`) : un seul jour manqué entre deux
/// jours réussis est pardonné, une fois tous les 14 jours. Ici, on ne fait que le montrer.
public enum StreakJoker: Equatable, Sendable {
    /// Prêt pour un jour manqué.
    case ready
    /// Hier manque : la série tient si elle continue aujourd'hui.
    case atStake
    /// Déjà servi ; de nouveau prêt ce jour-là.
    case used(back: DayKey)
    /// Trop de jours manqués : la série repartira à 1. Le serveur garde l'ancien nombre jusqu'au prochain jour réussi.
    case lost

    public static let cooldownDays = 14

    /// Nil si le serveur ne dit pas quand la série a avancé.
    public static func of(_ streak: GamificationSummary.Streak, today: DayKey) -> StreakJoker? {
        guard let last = streak.lastSuccessDate.flatMap({ DayKey(String($0.prefix(10))) }) else { return nil }
        // Même lecture que le serveur : le jour du joker est la date telle qu'il l'a écrite.
        let back = streak.graceUsedAt.flatMap { DayKey(String($0.prefix(10))) }?.adding(days: cooldownDays)
        let isReady = back.map { today >= $0 } ?? true
        switch DayMath.days(from: last, to: today) {
        case ...1:
            guard !isReady, let back else { return .ready }
            return .used(back: back)
        case 2 where isReady: return .atStake
        default: return .lost
        }
    }

    /// Le jour pardonné : la veille du jour où le joker a servi.
    public static func savedDay(_ streak: GamificationSummary.Streak, timeZone: TimeZone) -> DayKey? {
        WorkoutDates.parse(streak.graceUsedAt).map { DayKey(date: $0, timeZone: timeZone).adding(days: -1) }
    }
}

// MARK: Poids

/// La tendance du poids : la moyenne des pesées des 7 derniers jours lisse l'eau et le sel.
public struct WeightTrendSummary: Equatable, Sendable {
    /// La dernière pesée.
    public var latest: ProfileWeightPoint
    /// Moyenne des pesées des 7 jours finissant aujourd'hui (nil sans pesée récente).
    public var average7: Double?
    /// Écart de la moyenne sur 30 jours (moyenne du jour − moyenne d'il y a 30 jours).
    public var change30: Double?
    /// Le même écart ramené à une semaine.
    public var weeklyRate: Double? { change30.map { $0 / 30 * 7 } }
}

public enum ProfileWeightTrend {
    /// Moyenne des pesées sur les `window` jours finissant le jour `day` (inclus) ; nil sans pesée.
    public static func average(_ points: [ProfileWeightPoint], endingOn day: DayKey, window: Int = 7) -> Double? {
        let start = day.adding(days: -(max(window, 1) - 1))
        let values = points.filter { $0.day >= start && $0.day <= day }.map(\.kg)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// La courbe lissée, un point par pesée (moyenne des 7 jours qui finissent ce jour-là).
    public static func smoothed(_ points: [ProfileWeightPoint], window: Int = 7) -> [ProfileWeightPoint] {
        points.compactMap { point in
            guard let kg = average(points, endingOn: point.day, window: window) else { return nil }
            return ProfileWeightPoint(day: point.day, kg: kg, bodyFatPercent: nil, waistCm: nil)
        }
    }

    public static func summary(_ points: [ProfileWeightPoint], today: DayKey) -> WeightTrendSummary? {
        guard let latest = points.max(by: { $0.day < $1.day }) else { return nil }
        let now = average(points, endingOn: today)
        let before = average(points, endingOn: today.adding(days: -30))
        let change: Double? = {
            guard let now, let before else { return nil }
            return now - before
        }()
        return WeightTrendSummary(latest: latest, average7: now, change30: change)
    }
}

// MARK: Mensurations

public enum MeasurementKind: String, CaseIterable, Sendable {
    case waist, hips, chest, arm, thigh, neck, bodyFat

    func value(in entry: DayEntry) -> Double? {
        let raw: Double?
        switch self {
        case .waist: raw = entry.waistCm
        case .hips: raw = entry.hipsCm
        case .chest: raw = entry.chestCm
        case .arm: raw = entry.armCm
        case .thigh: raw = entry.thighCm
        case .neck: raw = entry.neckCm
        case .bodyFat: raw = entry.bodyFatPercent
        }
        guard let raw, raw > 0 else { return nil }
        return raw
    }
}

/// Une mensuration : la dernière valeur et l'écart avec la première de la période.
public struct MeasurementChange: Equatable, Identifiable, Sendable {
    public var kind: MeasurementKind
    public var latest: Double
    public var latestDay: DayKey
    /// nil s'il n'y a qu'une mesure sur la période.
    public var delta: Double?
    public var id: String { kind.rawValue }
}

public enum Measurements {
    public static func changes(_ entries: [DayEntry]) -> [MeasurementChange] {
        let dated = entries.compactMap { entry -> (DayKey, DayEntry)? in
            guard let day = entry.day else { return nil }
            return (day, entry)
        }.sorted { $0.0 < $1.0 }
        return MeasurementKind.allCases.compactMap { kind in
            let values = dated.compactMap { pair -> (DayKey, Double)? in
                guard let value = kind.value(in: pair.1) else { return nil }
                return (pair.0, value)
            }
            guard let first = values.first, let last = values.last else { return nil }
            return MeasurementChange(kind: kind, latest: last.1, latestDay: last.0, delta: values.count > 1 ? last.1 - first.1 : nil)
        }
    }
}
