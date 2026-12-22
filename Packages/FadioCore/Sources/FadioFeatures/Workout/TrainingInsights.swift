import Foundation

// Lectures d'affichage de l'onglet Entraînement (refonte, lot 3) : charge 7 j / 28 j, muscles travaillés,
// volume par semaine, programme de la semaine. Ce ne sont que des sommes de valeurs du serveur
// (`/workouts/load-summary`, `/workouts/sessions`) : rien n'est recalculé de ce que l'API calcule.

/// La métrique de charge choisie à l'écran.
public enum LoadMetric: String, CaseIterable, Hashable, Sendable {
    case volume, reps, duration

    func value(_ session: LoadSessionSummary) -> Double {
        switch self {
        case .volume: return session.volumeKg ?? 0
        case .reps: return session.reps ?? 0
        case .duration: return session.durationSec ?? 0
        }
    }
}

/// Où se situe la charge relative (ACWR = 7 derniers jours / moyenne hebdomadaire des 28 derniers).
public enum LoadZone: Equatable, Sendable {
    /// Moins de 0,8 : on peut en faire plus.
    case low
    /// 0,8 à 1,3 : zone idéale.
    case ideal
    /// Plus de 1,3 : risque de surmenage.
    case high

    public static let idealRange: ClosedRange<Double> = 0.8...1.3

    public init(ratio: Double) {
        if ratio < Self.idealRange.lowerBound {
            self = .low
        } else if ratio > Self.idealRange.upperBound {
            self = .high
        } else {
            self = .ideal
        }
    }
}

/// La charge d'entraînement et les muscles, d'après `load-summary`.
public struct TrainingLoad: Equatable, Sendable {
    /// Somme des 7 derniers jours (aujourd'hui compris).
    public var acute: Double
    /// Moyenne hebdomadaire des 28 derniers jours.
    public var chronic: Double
    /// `acute / chronic`, nil sans historique.
    public var ratio: Double?
    /// Séries de travail par muscle sur les 7 derniers jours, du plus au moins travaillé.
    public var muscles: [MuscleLoad]
    /// Les séances cardio de la période (temps et distance).
    public var cardio: [LoadSessionSummary]

    public var zone: LoadZone? { ratio.map(LoadZone.init(ratio:)) }

    public init(summary: LoadSummary, today: DayKey, metric: LoadMetric = .volume) {
        let sessions = summary.sessions
        let weekStart = today.adding(days: -6)
        let monthStart = today.adding(days: -27)
        func inRange(_ s: LoadSessionSummary, _ from: DayKey) -> Bool {
            guard let day = s.day else { return false }
            return day >= from && day <= today
        }
        let acuteSessions = sessions.filter { inRange($0, weekStart) }
        acute = acuteSessions.reduce(0) { $0 + metric.value($1) }
        let month = sessions.filter { inRange($0, monthStart) }.reduce(0) { $0 + metric.value($1) }
        chronic = month / 4
        ratio = chronic > 0 ? ((acute / chronic) * 100).rounded() / 100 : nil
        muscles = TrainingLoad.muscles(from: acuteSessions.isEmpty ? [] : acuteSessions, fallback: summary.groups)
        cardio = sessions.filter { $0.isCardio == true && inRange($0, monthStart) }
    }

    /// Additionne les séries par muscle ; sans détail par séance, on prend les groupes du résumé.
    static func muscles(from sessions: [LoadSessionSummary], fallback: [MuscleLoad]) -> [MuscleLoad] {
        var totals: [String: MuscleLoad] = [:]
        for session in sessions {
            for load in session.byMuscle where load.muscle != "other" && load.muscle != "cardio" {
                var current = totals[load.muscle] ?? MuscleLoad(muscle: load.muscle, sets: 0, volumeKg: 0, sessions: 0)
                current.sets = (current.sets ?? 0) + (load.sets ?? 0)
                current.volumeKg = (current.volumeKg ?? 0) + (load.volumeKg ?? 0)
                current.sessions = (current.sessions ?? 0) + 1
                totals[load.muscle] = current
            }
        }
        let list = totals.isEmpty ? fallback : Array(totals.values)
        return list.sorted { lhs, rhs in
            let l = lhs.sets ?? 0, r = rhs.sets ?? 0
            return l != r ? l > r : lhs.muscle < rhs.muscle
        }
    }

    /// Intensité relative d'un muscle (0 à 1) pour la carte des muscles.
    public func intensity(of muscle: String) -> Double {
        guard let top = muscles.first?.sets, top > 0 else { return 0 }
        return min(1, (muscles.first { $0.muscle == muscle }?.sets ?? 0) / top)
    }
}

/// Une semaine de la courbe de volume.
public struct WeeklyVolume: Equatable, Identifiable, Sendable {
    public var weekStart: DayKey
    public var value: Double
    public var sessions: Int
    public var id: String { weekStart.rawValue }

    /// `count` semaines (lundi → dimanche), la dernière étant celle de `currentWeekStart`.
    public static func series(_ summary: LoadSummary, currentWeekStart: DayKey, count: Int = 8, metric: LoadMetric = .volume) -> [WeeklyVolume] {
        guard count > 0 else { return [] }
        return (0..<count).map { offset in
            let start = currentWeekStart.adding(days: -7 * (count - 1 - offset))
            let end = start.adding(days: 6)
            let inWeek = summary.sessions.filter { session in
                guard let day = session.day else { return false }
                return day >= start && day <= end
            }
            return WeeklyVolume(weekStart: start, value: inWeek.reduce(0) { $0 + metric.value($1) }, sessions: inWeek.count)
        }
    }

    /// Évolution de la dernière semaine par rapport à la moyenne des précédentes (en %), nil sans base.
    /// Nil aussi tant que la semaine en cours est vide : un lundi sans séance n'est pas une chute de 100 %.
    public static func trendPercent(_ series: [WeeklyVolume]) -> Int? {
        guard series.count > 1, let last = series.last, last.value > 0 else { return nil }
        let previous = series.dropLast().filter { $0.value > 0 }
        guard !previous.isEmpty else { return nil }
        let average = previous.reduce(0) { $0 + $1.value } / Double(previous.count)
        guard average > 0 else { return nil }
        return Int(((last.value - average) / average * 100).rounded())
    }
}

/// Un jour du programme de la semaine.
public struct TrainingWeekDay: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        /// Une séance faite ce jour-là.
        case done
        /// Une séance prévue (ou en cours) ce jour-là.
        case planned
        /// Rien de prévu.
        case rest
    }

    public var day: DayKey
    public var state: State
    /// Le nom de la séance (faite ou prévue).
    public var name: String?
    public var sessionId: String?
    public var isToday: Bool
    public var id: String { day.rawValue }

    /// Les 7 jours de la semaine de `weekStart`, d'après les séances du serveur.
    public static func week(from weekStart: DayKey, today: DayKey, sessions: [WorkoutSession]) -> [TrainingWeekDay] {
        (0..<7).map { offset in
            let day = weekStart.adding(days: offset)
            let onDay = sessions.filter { $0.entryDay == day && $0.statusValue != .cancelled }
            let done = onDay.first { $0.statusValue == .completed }
            let planned = onDay.first { $0.statusValue == .planned || $0.statusValue == .inProgress }
            if let done {
                return TrainingWeekDay(day: day, state: .done, name: done.name, sessionId: done.id, isToday: day == today)
            }
            if let planned {
                return TrainingWeekDay(day: day, state: .planned, name: planned.name, sessionId: planned.id, isToday: day == today)
            }
            return TrainingWeekDay(day: day, state: .rest, name: nil, sessionId: nil, isToday: day == today)
        }
    }
}

/// Ce que l'onglet propose de démarrer aujourd'hui.
public enum TodayTraining: Equatable, Sendable {
    /// Une séance en cours sur le serveur (autre appareil) : la reprendre.
    case inProgress(WorkoutSession)
    /// La séance prévue aujourd'hui.
    case planned(WorkoutSession)
    /// Pas de séance prévue : le jour de programme qui suit le dernier fait.
    case nextRoutineDay(routine: Routine, day: RoutineDay)
    /// Rien à proposer (aucun programme).
    case nothingPlanned

    /// La dernière séance terminée ce jour-là.
    public static func lastDone(on day: DayKey, sessions: [WorkoutSession]) -> WorkoutSession? {
        sessions.last { $0.entryDay == day && $0.statusValue == .completed }
    }

    /// Choisit la séance du jour.
    public static func pick(today: DayKey, sessions: [WorkoutSession], routines: [Routine], recent: [WorkoutSession]) -> TodayTraining {
        let todays = sessions.filter { $0.entryDay == today }
        if let running = todays.first(where: { $0.statusValue == .inProgress }) { return .inProgress(running) }
        if let planned = todays.first(where: { $0.statusValue == .planned }) { return .planned(planned) }
        guard let routine = routines.first(where: { !$0.isArchived && !($0.days ?? []).isEmpty }) else { return .nothingPlanned }
        let days = routine.sortedDays.filter { !($0.exercises ?? []).isEmpty }
        guard let first = days.first else { return .nothingPlanned }
        let lastDone = recent.first { $0.statusValue == .completed && $0.sourceRoutineId == routine.id }
        if let lastDayId = lastDone?.sourceRoutineDayId, let index = days.firstIndex(where: { $0.id == lastDayId }) {
            return .nextRoutineDay(routine: routine, day: days[(index + 1) % days.count])
        }
        return .nextRoutineDay(routine: routine, day: first)
    }
}

/// Un record, typé pour l'affichage (le type brut du serveur reste dans `PersonalRecord.type`).
public enum RecordKind: Equatable, Sendable {
    case weight, reps, oneRepMax, volume, other

    public init(_ raw: String?) {
        let value = (raw ?? "").lowercased()
        if value.contains("e1rm") || value.contains("1rm") || value.contains("one_rep") {
            self = .oneRepMax
        } else if value.contains("volume") {
            self = .volume
        } else if value.contains("rep") {
            self = .reps
        } else if value.contains("weight") {
            self = .weight
        } else {
            self = .other
        }
    }
}
