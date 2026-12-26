import Foundation

// La mise en scène d'une séance partagée dans le fil (lot Social) : ce qu'on met en avant, dans quel ordre.
// Valeurs typées seulement : la vue traduit.

/// Un point du tracé ramené dans un carré unité (x vers l'est, y vers le bas, nord en haut).
public struct SocialRoutePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Une barre du mini-graphique : la charge estimée d'un exercice, relative au plus chargé.
public struct SocialExerciseBar: Equatable, Identifiable, Sendable {
    public var name: String
    /// 0…1.
    public var share: Double
    public var id: String { name }

    public init(name: String, share: Double) {
        self.name = name
        self.share = share
    }
}

/// Ce que la carte d'une séance montre.
public struct WorkoutCardHighlights: Equatable, Sendable {
    public enum Stat: Equatable, Sendable {
        case duration(seconds: Double)
        case volume(kg: Double)
        case sets(Int)
        case calories(Double)
        case distance(km: Double)
        case pace(secondsPerKm: Double)
    }

    /// Le record en bandeau (le plus parlant), s'il y en a un.
    public var headlineRecord: SharedPersonalRecord?
    /// Les autres records de la séance.
    public var otherRecordCount: Int
    /// Trois chiffres au plus.
    public var stats: [Stat]
    /// Trois exercices au plus : ceux d'un record d'abord, puis les plus chargés.
    public var keyExercises: [SharedExerciseLine]
    /// Exercices de la séance qui ne sont pas montrés.
    public var moreExerciseCount: Int
    /// Le mini-graphique (vide s'il y a moins de deux exercices chargés).
    public var bars: [SocialExerciseBar]
    public var isRun: Bool
    /// Le tracé normalisé (vide sans données).
    public var route: [SocialRoutePoint]
    public var sessionNumber: Int?
    public var milestone: Int?

    /// Les records qui se lisent sans rien savoir passent d'abord (charge, puis 1RM estimé, reps, volume).
    static let recordOrder: [SharedRecordKind] = [.maxWeight, .bestE1RM, .maxReps, .maxVolume]

    public static func make(_ workout: SharedWorkoutSummary) -> WorkoutCardHighlights {
        let records = workout.personalRecords.enumerated().sorted { lhs, rhs in
            let a = lhs.element.kind.flatMap { recordOrder.firstIndex(of: $0) } ?? recordOrder.count
            let b = rhs.element.kind.flatMap { recordOrder.firstIndex(of: $0) } ?? recordOrder.count
            return a != b ? a < b : lhs.offset < rhs.offset
        }.map(\.element)
        let headline = records.first
        let otherCount = max(0, max(records.count, workout.prCount ?? 0) - (headline == nil ? 0 : 1))

        let distance = positive(workout.distanceKm)
        let duration = positive(workout.durationSec)
        let isRun = distance != nil
        var stats: [Stat] = []
        if let distance {
            stats.append(.distance(km: distance))
            if let paceValue = pace(workout) { stats.append(.pace(secondsPerKm: paceValue)) }
            if let duration { stats.append(.duration(seconds: duration)) }
        } else {
            if let duration { stats.append(.duration(seconds: duration)) }
            if let volume = positive(workout.totalVolumeKg) { stats.append(.volume(kg: volume)) }
            if let sets = workout.setCount, sets > 0 { stats.append(.sets(sets)) }
            if let calories = positive(workout.activeCalories) { stats.append(.calories(calories)) }
        }
        stats = Array(stats.prefix(3))

        let recordNames = Set(records.map { $0.exerciseName.lowercased() })
        let ordered = workout.exercises.enumerated().sorted { lhs, rhs in
            let aRecord = recordNames.contains(lhs.element.name.lowercased())
            let bRecord = recordNames.contains(rhs.element.name.lowercased())
            if aRecord != bRecord { return aRecord }
            let a = load(lhs.element), b = load(rhs.element)
            return a != b ? a > b : lhs.offset < rhs.offset
        }.map(\.element)
        let key = Array(ordered.prefix(3))
        let total = max(workout.exerciseCount ?? 0, workout.exercises.count)

        return WorkoutCardHighlights(
            headlineRecord: headline,
            otherRecordCount: otherCount,
            stats: stats,
            keyExercises: key,
            moreExerciseCount: max(0, total - key.count),
            bars: bars(workout.exercises),
            isRun: isRun,
            route: normalizedRoute(workout.route),
            sessionNumber: workout.sessionNumber.flatMap { $0 > 0 ? $0 : nil },
            milestone: workout.milestone.flatMap { $0 > 0 ? $0 : nil }
        )
    }

    /// Vrai si la carte n'a rien de plus à montrer qu'un titre.
    public var isEmpty: Bool {
        headlineRecord == nil && stats.isEmpty && keyExercises.isEmpty && route.isEmpty
    }

    /// La charge estimée d'un exercice : séries × répétitions × charge (au moins la charge).
    static func load(_ exercise: SharedExerciseLine) -> Double {
        let weight = max(exercise.topWeightKg ?? 0, 0)
        let reps = max(exercise.topReps ?? 1, 1)
        let sets = Double(max(exercise.setCount ?? 1, 1))
        return weight * reps * sets
    }

    static func bars(_ exercises: [SharedExerciseLine]) -> [SocialExerciseBar] {
        let loaded = exercises.filter { load($0) > 0 }
        guard loaded.count >= 2, let top = loaded.map(load).max(), top > 0 else { return [] }
        return loaded.map { SocialExerciseBar(name: $0.name, share: load($0) / top) }
    }

    /// L'allure : donnée par le serveur, sinon la durée divisée par la distance.
    static func pace(_ workout: SharedWorkoutSummary) -> Double? {
        if let pace = positive(workout.paceSecPerKm) { return pace }
        guard let distance = positive(workout.distanceKm), let duration = positive(workout.durationSec) else { return nil }
        return duration / distance
    }

    /// Le tracé dans un carré unité, proportions gardées (longitude corrigée par la latitude).
    public static func normalizedRoute(_ points: [SharedRoutePoint]) -> [SocialRoutePoint] {
        guard points.count >= 2 else { return [] }
        let meanLat = points.map(\.latitude).reduce(0, +) / Double(points.count)
        let scaleX = cos(meanLat * Double.pi / 180)
        let xs = points.map { $0.longitude * scaleX }
        let ys = points.map(\.latitude)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [] }
        let span = max(maxX - minX, maxY - minY)
        guard span > 0 else { return [] }
        let offsetX = (span - (maxX - minX)) / 2
        let offsetY = (span - (maxY - minY)) / 2
        return zip(xs, ys).map { pair in
            SocialRoutePoint(x: (pair.0 - minX + offsetX) / span, y: 1 - (pair.1 - minY + offsetY) / span)
        }
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }
}

/// Le partage proposé en haut du fil : ma dernière séance terminée, pas encore partagée.
public enum SocialSharePrompt {
    public static func candidate(sessions: [WorkoutSession], feed: [FeedItem], today: DayKey,
                                 maxAgeDays: Int = 2) -> WorkoutSession? {
        let shared = Set(feed.compactMap { $0.workout?.sessionId ?? $0.post?.sessionId })
        let oldest = today.adding(days: -maxAgeDays)
        let eligible = sessions.filter { session in
            guard session.status == WorkoutStatus.completed.rawValue,
                  let day = session.entryDate.flatMap({ DayKey(String($0.prefix(10))) }),
                  day >= oldest, day <= today else { return false }
            return !shared.contains(session.id)
        }
        return eligible.max { lhs, rhs in
            let a = lhs.entryDate ?? "", b = rhs.entryDate ?? ""
            if a != b { return a < b }
            return (lhs.finishedAt ?? lhs.completedAt ?? "") < (rhs.finishedAt ?? rhs.completedAt ?? "")
        }
    }
}

/// L'activité des amis dans le fil.
public enum SocialActivity {
    /// Les auteurs (hors moi) qui ont publié depuis le début de `day`.
    public static func activeAuthorIDs(_ feed: [FeedItem], since day: DayKey, context: FadioContext,
                                       excluding me: String?) -> Set<String> {
        let start = context.startOfDay(day)
        var ids = Set<String>()
        for item in feed {
            guard let author = item.author?.id ?? item.post?.author?.id, author != me,
                  let date = SocialTime.date(item.createdAt), date >= start else { continue }
            ids.insert(author)
        }
        return ids
    }

    /// La dernière publication d'un ami depuis le début de `day` (un appui sur son rond y mène).
    public static func latestItem(by authorID: String, in feed: [FeedItem], since day: DayKey, context: FadioContext) -> FeedItem? {
        let start = context.startOfDay(day)
        return feed.filter { ($0.author?.id ?? $0.post?.author?.id) == authorID }
            .compactMap { item in SocialTime.date(item.createdAt).map { (item: item, date: $0) } }
            .filter { $0.date >= start }
            .max { $0.date < $1.date }?.item
    }
}
