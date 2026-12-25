import Foundation

// Deux lectures des six dernières semaines : la semaine par muscle, et les charges qui ne montent plus.

/// Le pas de charge : fin aux petits haltères, 2,5 kg à la barre et aux machines.
public enum LoadStep {
    public static func kg(equipment: String?, weightKg: Double) -> Double {
        guard equipment?.lowercased().contains("dumbbell") == true else { return 2.5 }
        return weightKg > 0 && weightKg <= 10 ? 1 : 2
    }
}

/// La meilleure série d'un exercice, un jour donné.
public struct LoadEffort: Equatable, Sendable {
    public var day: DayKey
    public var weightKg: Double
    public var reps: Int

    public init(day: DayKey, weightKg: Double, reps: Int) {
        self.day = day
        self.weightKg = weightKg
        self.reps = reps
    }

    static func isWeaker(_ a: LoadEffort, _ b: LoadEffort) -> Bool { (a.weightKg, a.reps) < (b.weightKg, b.reps) }

    /// La série la plus lourde, puis la plus longue. Nil sans charge (poids du corps, cardio).
    static func best(_ sets: [(weightKg: Double?, reps: Int?)], day: DayKey) -> LoadEffort? {
        sets.compactMap { set in
            guard let weight = set.weightKg, weight > 0, let reps = set.reps, reps > 0 else { return nil }
            return LoadEffort(day: day, weightKg: weight, reps: reps)
        }.max(by: isWeaker)
    }

    init?(_ point: ProgressionPoint) {
        guard let day = point.day else { return nil }
        let sets: [(weightKg: Double?, reps: Int?)]
        if let known = point.sets, !known.isEmpty {
            sets = known.filter { $0.isWarmup != true }.map { (weightKg: $0.weightKg, reps: $0.reps) }
        } else {
            sets = [(weightKg: point.bestWeightKg, reps: point.bestReps)]
        }
        guard let best = Self.best(sets, day: day) else { return nil }
        self = best
    }
}

/// Une charge qui ne monte plus, et comment en sortir : une séance plus légère, puis on revient.
public struct LoadTrend: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Au moins trois séances à la même charge, sans une répétition de plus.
        case stalled
        /// La séance plus légère est faite : on revient à la charge d'avant.
        case comeBack
    }

    public var kind: Kind
    /// Le nombre de séances sans progrès.
    public var sessions: Int
    public var stalledKg: Double
    public var lighterKg: Double
    public var reps: Int

    /// La charge à prendre à la prochaine séance.
    public var nextKg: Double { kind == .stalled ? lighterKg : stalledKg }

    /// Six semaines, partout : la fiche, l'aperçu et Progression comptent les mêmes séances.
    public static let windowDays = 42
    public static let minimumSessions = 3
    /// Assez de points pour couvrir la fenêtre.
    static let pointLimit = 30

    public static func read(_ efforts: [LoadEffort], equipment: String?, today: DayKey) -> LoadTrend? {
        // Une machine d'assistance s'allège quand on progresse : la règle y serait fausse.
        guard equipment?.lowercased().contains("assist") != true else { return nil }
        let first = today.adding(days: 1 - windowDays)
        var byDay: [DayKey: LoadEffort] = [:]
        for effort in efforts where effort.day >= first && effort.day <= today {
            if let known = byDay[effort.day], !LoadEffort.isWeaker(known, effort) { continue }
            byDay[effort.day] = effort
        }
        let recent = byDay.values.sorted { $0.day < $1.day }
        if let trend = stall(recent, equipment: equipment) { return trend }
        // Une séance allégée juste après un blocage (jusqu'à un quart de moins).
        guard let last = recent.last, var trend = stall(Array(recent.dropLast()), equipment: equipment),
              last.weightKg < trend.stalledKg, last.weightKg >= trend.stalledKg * 0.75 else { return nil }
        trend.kind = .comeBack
        return trend
    }

    private static func stall(_ efforts: [LoadEffort], equipment: String?) -> LoadTrend? {
        guard let last = efforts.last else { return nil }
        // La fin de la liste, tant que la charge est la même.
        var run: [LoadEffort] = []
        for effort in efforts.reversed() {
            guard abs(effort.weightKg - last.weightKg) < 0.01 else { break }
            run.insert(effort, at: 0)
        }
        while run.count >= minimumSessions {
            let reps = run[0].reps
            if run.dropFirst().allSatisfy({ $0.reps <= reps }) {
                guard let lighter = lighterKg(than: last.weightKg, equipment: equipment) else { return nil }
                return LoadTrend(kind: .stalled, sessions: run.count, stalledKg: last.weightKg, lighterKg: lighter, reps: reps)
            }
            run.removeFirst()
        }
        return nil
    }

    /// Environ 10 % de moins, au pas de charge près.
    static func lighterKg(than weight: Double, equipment: String?) -> Double? {
        let step = LoadStep.kg(equipment: equipment, weightKg: weight)
        let rounded = (weight * 0.9 / step).rounded() * step
        let lighter = rounded < weight ? rounded : weight - step
        return lighter > 0 ? lighter : nil
    }
}

public extension ExerciseProgression {
    /// La charge qui bloque sur cet exercice, s'il y en a une.
    func loadTrend(today: DayKey, excluding sessionId: String? = nil) -> LoadTrend? {
        let kept = points.filter { $0.sessionId == nil || $0.sessionId != sessionId }
        return LoadTrend.read(kept.compactMap { LoadEffort($0) }, equipment: exercise?.equipment, today: today)
    }
}

/// Un exercice dont la charge ne monte plus.
public struct StalledExercise: Equatable, Identifiable, Sendable {
    public var exerciseId: String
    public var name: String
    public var trend: LoadTrend

    public var id: String { exerciseId }

    /// Les exercices bloqués, le plus ancien blocage d'abord.
    public static func list(_ sessions: [WorkoutSession], today: DayKey, limit: Int = 3) -> [StalledExercise] {
        var efforts: [String: [LoadEffort]] = [:]
        var details: [String: (day: DayKey, name: String, equipment: String?)] = [:]
        for session in sessions {
            guard let day = session.entryDay else { continue }
            for item in session.exercises ?? [] {
                guard let id = item.exerciseId ?? item.exercise?.id else { continue }
                let sets = (item.sets ?? []).filter { $0.isCompleted && $0.setTypeValue != .warmup }
                guard let best = LoadEffort.best(sets.map { (weightKg: $0.weightKg, reps: $0.reps) }, day: day) else { continue }
                efforts[id, default: []].append(best)
                if let known = details[id], known.day >= day { continue }
                details[id] = (day: day, name: item.exercise?.displayName ?? item.name ?? "", equipment: item.exercise?.equipment)
            }
        }
        let stalled = efforts.compactMap { id, list -> StalledExercise? in
            guard let detail = details[id], !detail.name.isEmpty,
                  let trend = LoadTrend.read(list, equipment: detail.equipment, today: today), trend.kind == .stalled else { return nil }
            return StalledExercise(exerciseId: id, name: detail.name, trend: trend)
        }
        let sorted = stalled.sorted { a, b in
            a.trend.sessions == b.trend.sessions ? a.name < b.name : a.trend.sessions > b.trend.sessions
        }
        return Array(sorted.prefix(limit))
    }
}

/// Un muscle qu'on n'a pas travaillé cette semaine.
public struct NeglectedMuscle: Equatable, Identifiable, Sendable {
    public var group: MuscleGroup
    /// Jours depuis la dernière fois ; nil s'il n'apparaît pas dans les six semaines lues.
    public var days: Int?

    public var id: String { group.rawValue }
}

/// Les 7 derniers jours par muscle, et ce qui a été oublié.
public struct MuscleWeek: Equatable, Sendable {
    public var shares: [MuscleShare]
    public var neglected: [NeglectedMuscle]

    static let watched: [MuscleGroup] = [.chest, .back, .shoulders, .biceps, .triceps, .core, .quads, .hamstrings, .glutes, .calves]
    private static let thighs: [MuscleGroup] = [.quads, .hamstrings, .glutes]

    /// - Parameter sessions: les séances terminées des six dernières semaines, avec leurs exercices.
    public init(sessions: [WorkoutSession], today: DayKey, limit: Int = 3) {
        var ages: [String: Int] = [:]
        for age in 0..<LoadTrend.windowDays { ages[today.adding(days: -age).rawValue] = age }
        let dated = sessions.compactMap { session -> (session: WorkoutSession, age: Int)? in
            guard let day = session.entryDay, let age = ages[day.rawValue] else { return nil }
            return (session: session, age: age)
        }
        // Les mêmes séries que le mannequin d'une séance : principal 1, secondaire une demie.
        shares = MuscleFocus.shares(dated.filter { $0.age < 7 }.flatMap { MuscleFocus.items($0.session) })
        neglected = []
        // Une semaine sans muscu se dit en une phrase, pas en liste de reproches.
        guard !shares.isEmpty else { return }

        var last: [MuscleGroup: Int] = [:]
        for entry in dated {
            for share in MuscleFocus.shares(entry.session) { last[share.group] = min(last[share.group] ?? entry.age, entry.age) }
        }
        // « Jamais » ne se dit qu'avec un vrai recul : au moins quatre semaines d'historique.
        let hasHistory = (dated.map(\.age).max() ?? 0) >= 28
        var missing = Self.watched.compactMap { group -> NeglectedMuscle? in
            if let days = last[group] { return days >= 7 ? NeglectedMuscle(group: group, days: days) : nil }
            return hasHistory ? NeglectedMuscle(group: group, days: nil) : nil
        }
        // Cuisses et fessiers tous oubliés : une seule ligne, « Jambes ».
        let legs = missing.filter { Self.thighs.contains($0.group) }
        if legs.count == Self.thighs.count {
            missing.removeAll { Self.thighs.contains($0.group) }
            missing.append(NeglectedMuscle(group: .legs, days: legs.compactMap(\.days).min()))
        }
        // Ce qu'on travaille d'habitude passe avant ce qu'on ne fait jamais.
        let sorted = missing.sorted { a, b in
            let left = a.days ?? -1, right = b.days ?? -1
            return left == right ? a.group.rawValue < b.group.rawValue : left > right
        }
        neglected = Array(sorted.prefix(limit))
    }
}
