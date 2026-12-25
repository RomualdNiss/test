import Foundation

// Deux lectures des six dernières semaines : la semaine par muscle, et les charges qui ne montent plus.

/// Le pas de charge : fin aux petits haltères, 2,5 kg à la barre et aux machines.
public enum LoadStep {
    public static func kg(equipment: String?, weightKg: Double) -> Double {
        guard equipment?.lowercased().contains("dumbbell") == true else { return 2.5 }
        return weightKg > 0 && weightKg <= 10 ? 1 : 2
    }

    /// Le plus petit ajout : 1,25 kg sur une barre, sinon le pas de l'appareil ou de l'haltère.
    static func smallestKg(equipment: String?, weightKg: Double) -> Double {
        let name = equipment?.lowercased() ?? ""
        return name.contains("bar") || name.contains("smith") ? 1.25 : kg(equipment: equipment, weightKg: weightKg)
    }
}

/// La meilleure série d'un exercice, un jour donné.
public struct LoadEffort: Equatable, Sendable {
    public var day: DayKey
    public var weightKg: Double
    public var reps: Int
    /// L'effort le plus haut noté à cette charge, sur 10.
    public var rpe: Double?

    public init(day: DayKey, weightKg: Double, reps: Int, rpe: Double? = nil) {
        self.day = day
        self.weightKg = weightKg
        self.reps = reps
        self.rpe = rpe
    }

    static func isWeaker(_ a: LoadEffort, _ b: LoadEffort) -> Bool { (a.weightKg, a.reps) < (b.weightKg, b.reps) }

    /// La série la plus lourde, puis la plus longue. Nil sans charge (poids du corps, cardio).
    static func best(_ sets: [LoadEffort]) -> LoadEffort? {
        let loaded = sets.filter { $0.weightKg > 0 && $0.reps > 0 }
        guard var best = loaded.max(by: isWeaker) else { return nil }
        best.rpe = loaded.filter { $0.weightKg == best.weightKg }.compactMap(\.rpe).max()
        return best
    }

    init?(_ item: SessionExercise, day: DayKey) {
        let sets = (item.sets ?? []).filter { $0.isCompleted && $0.setTypeValue != .warmup }
        guard let best = Self.best(sets.map { LoadEffort(day: day, weightKg: $0.weightKg ?? 0, reps: $0.reps ?? 0, rpe: $0.rpe) }) else { return nil }
        self = best
    }

    init?(_ point: ProgressionPoint) {
        guard let day = point.day else { return nil }
        let sets = (point.sets ?? []).filter { $0.isWarmup != true }
        guard let best = Self.best(sets.map { LoadEffort(day: day, weightKg: $0.weightKg ?? 0, reps: $0.reps ?? 0) }) else { return nil }
        self = best
    }
}

/// Une charge qui ne monte plus, et le conseil qui va avec. Redescendre n'est proposé que si la fatigue se voit.
public struct LoadTrend: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Trois ou quatre séances stables : une répétition ou un petit disque de plus.
        case push
        /// Cinq séances et plus : changer quelque chose dans l'entraînement.
        case change
        /// Les répétitions baissent, ou l'effort est au maximum à chaque fois : récupérer, puis alléger une séance.
        case tired
        /// La séance plus légère est faite : on revient à la charge d'avant.
        case comeBack
    }

    public var kind: Kind
    /// Le nombre de séances sans progrès.
    public var sessions: Int
    public var stalledKg: Double
    /// La charge de la séance allégée.
    public var lighterKg: Double
    /// Le plus petit cran au-dessus.
    public var heavierKg: Double
    /// Le mieux fait à cette charge.
    public var reps: Int

    /// Six semaines, partout : la fiche, l'aperçu, la séance et Progression comptent les mêmes séances.
    public static let windowDays = 42
    public static let minimumSessions = 3
    static let changeSessions = 5
    static let hardEffort: Double = 9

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
        // La séance allégée qu'on avait conseillée (jusqu'à un quart de moins).
        guard let last = recent.last, var trend = stall(Array(recent.dropLast()), equipment: equipment), trend.kind == .tired,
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
                let lighter = lighterKg(than: last.weightKg, equipment: equipment)
                let kind: Kind
                if lighter != nil, isTired(Array(run.suffix(minimumSessions))) {
                    kind = .tired
                } else {
                    kind = run.count >= changeSessions ? .change : .push
                }
                return LoadTrend(kind: kind, sessions: run.count, stalledKg: last.weightKg, lighterKg: lighter ?? last.weightKg,
                                 heavierKg: last.weightKg + LoadStep.smallestKg(equipment: equipment, weightKg: last.weightKg), reps: reps)
            }
            run.removeFirst()
        }
        return nil
    }

    /// Au moins deux répétitions perdues sans jamais remonter (une seule, c'est un jour sans), ou un effort de 9 ou 10 noté à chaque fois.
    private static func isTired(_ last: [LoadEffort]) -> Bool {
        let falls = zip(last, last.dropFirst()).allSatisfy { $1.reps <= $0.reps }
        if falls, let first = last.first, let end = last.last, first.reps - end.reps >= 2 { return true }
        return last.allSatisfy { ($0.rpe ?? 0) >= hardEffort }
    }

    /// Environ 10 % de moins, au pas de charge près.
    static func lighterKg(than weight: Double, equipment: String?) -> Double? {
        let step = LoadStep.kg(equipment: equipment, weightKg: weight)
        let rounded = (weight * 0.9 / step).rounded() * step
        let lighter = rounded < weight ? rounded : weight - step
        return lighter > 0 ? lighter : nil
    }

    /// Les séances à lire : terminées, avec leurs exercices, sur toute la fenêtre.
    static func query(today: DayKey) -> WorkoutSessionQuery {
        WorkoutSessionQuery(view: .full, status: .completed, from: today.adding(days: 1 - windowDays), to: today,
                            limit: WorkoutSessionQuery.maximumLimit)
    }

    /// Les charges à surveiller, par exercice. Nil si les séances n'ont pas pu être lues.
    static func load(reader: CachingReader, today: DayKey) async -> [String: LoadTrend]? {
        guard let page: Fresh<WorkoutSessionPage> = try? await reader.fetch(Endpoints.workoutSessions(query(today: today))) else { return nil }
        let all = StalledExercise.all(page.value.sessions, today: today)
        return Dictionary(all.map { ($0.exerciseId, $0.trend) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Un exercice dont la charge est à surveiller.
public struct StalledExercise: Equatable, Identifiable, Sendable {
    public var exerciseId: String
    public var name: String
    public var trend: LoadTrend

    public var id: String { exerciseId }

    /// Les exercices bloqués, le plus ancien blocage d'abord.
    public static func list(_ sessions: [WorkoutSession], today: DayKey, limit: Int = 3) -> [StalledExercise] {
        let sorted = all(sessions, today: today).filter { $0.trend.kind != .comeBack && !$0.name.isEmpty }.sorted { a, b in
            a.trend.sessions == b.trend.sessions ? a.name < b.name : a.trend.sessions > b.trend.sessions
        }
        return Array(sorted.prefix(limit))
    }

    static func all(_ sessions: [WorkoutSession], today: DayKey) -> [StalledExercise] {
        var efforts: [String: [LoadEffort]] = [:]
        var details: [String: (day: DayKey, name: String, equipment: String?)] = [:]
        for session in sessions {
            guard let day = session.entryDay else { continue }
            for item in session.exercises ?? [] {
                guard let id = item.exerciseId ?? item.exercise?.id, let best = LoadEffort(item, day: day) else { continue }
                efforts[id, default: []].append(best)
                if let known = details[id], known.day >= day { continue }
                details[id] = (day: day, name: item.exercise?.displayName ?? item.name ?? "", equipment: item.exercise?.equipment)
            }
        }
        return efforts.compactMap { id, list -> StalledExercise? in
            guard let detail = details[id], let trend = LoadTrend.read(list, equipment: detail.equipment, today: today) else { return nil }
            return StalledExercise(exerciseId: id, name: detail.name, trend: trend)
        }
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
