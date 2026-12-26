import Foundation
import Observation

/// Ce qu'Aujourd'hui lit en plus de la journée : les 4 dernières semaines (poids, balance, sommeil),
/// les séances terminées, les séries et la séance de demain. Lectures avec cache hors ligne.
@MainActor
@Observable
public final class TodayHistoryModel {
    public private(set) var entries: Loadable<[DayEntry]> = .idle
    public private(set) var completedSessions: [WorkoutSession] = []
    public private(set) var tomorrowSessions: [WorkoutSession] = []
    public private(set) var gamification: GamificationSummary?
    private var gamificationIsStale = false
    public private(set) var endDay: DayKey

    @ObservationIgnored public let context: FadioContext
    /// Jours lus (4 semaines : la projection n'en utilise que 7, le détail de balance aussi).
    public static let days = 28

    public init(context: FadioContext) {
        self.context = context
        endDay = context.today
    }

    public func load() async {
        let end = context.today
        endDay = end
        let start = end.adding(days: -(Self.days - 1))
        let reader = context.reader
        entries.startLoading()
        async let entriesResult = reader.load(Endpoints.entries(from: start, to: end),
                                              previous: entries.map { LenientList(items: $0) }, as: LenientList<DayEntry>.self)
        async let sessionsResult: Fresh<WorkoutSessionPage>? = try? reader.fetch(
            Endpoints.workoutSessions(WorkoutSessionQuery(status: .completed, from: start, to: end, limit: 60)))
        async let tomorrowResult: Fresh<WorkoutSessionPage>? = try? reader.fetch(
            Endpoints.workoutSessions(WorkoutSessionQuery(date: end.adding(days: 1))))
        async let gamificationResult: Fresh<GamificationSummary>? = try? reader.fetch(Endpoints.gamificationSummary())

        entries = await entriesResult.map(\.items)
        if let fresh = await sessionsResult { completedSessions = fresh.value.sessions.filter { $0.statusValue == .completed } }
        if let fresh = await tomorrowResult { tomorrowSessions = fresh.value.sessions }
        if let fresh = await gamificationResult {
            gamification = fresh.value
            gamificationIsStale = fresh.isStale
        }
    }

    public var weights: [WeightPoint] { WeightPoint.from(entries: entries.value ?? []) }

    /// La tendance 7 jours, la pesée du jour notée sur l'iPhone comprise.
    public func weightTrend(todayWeight: Double? = nil) -> WeightTrend? {
        var points = weights
        if let todayWeight {
            points.removeAll { $0.day == endDay }
            points.append(WeightPoint(day: endDay, kg: todayWeight))
        }
        return WeightTrend.compute(points: points, endingAt: endDay)
    }

    /// Les pesées des 7 derniers jours (pour la petite courbe).
    public func lastWeekWeights(todayWeight: Double? = nil) -> [WeightPoint] {
        let start = endDay.adding(days: -6)
        var points = weights.filter { $0.day >= start }
        if let todayWeight {
            points.removeAll { $0.day == endDay }
            points.append(WeightPoint(day: endDay, kg: todayWeight))
        }
        return points.sorted { $0.day < $1.day }
    }

    public func balanceDays(todayBalance: Double?) -> [BalanceDay] {
        EnergyHistory.lastDays(entries: entries.value ?? [], endingAt: endDay, count: 7, todayBalance: todayBalance)
    }

    public var sleepPerformance: SleepPerformance {
        SleepPerformance.build(entries: entries.value ?? [], sessions: completedSessions, endingAt: endDay)
    }

    /// Une série perdue repart à zéro tout de suite (le serveur, lui, attend le prochain jour réussi).
    public var streaks: [GamificationSummary.Streak] {
        let list = gamification?.streaks ?? []
        guard !gamificationIsStale else { return TodayStreaks.ordered(list) }
        return TodayStreaks.ordered(list.map { streak in
            guard StreakJoker.of(streak, today: endDay) == .lost else { return streak }
            var ended = streak
            ended.current = 0
            return ended
        })
    }
}

// MARK: - Recherche

/// Un résultat de recherche venu des données (les raccourcis de l'app sont rangés par la vue).
public enum SearchHit: Equatable, Hashable, Identifiable, Sendable {
    case exercise(id: String, name: String, detail: String?)
    /// `with` : l'exercice de la séance qui répond à la recherche, quand ce n'est pas son nom.
    case session(id: String, name: String, day: DayKey?, with: String?)
    case routine(id: String, name: String)

    public var id: String {
        switch self {
        case .exercise(let id, _, _): return "exercise-\(id)"
        case .session(let id, _, _, _): return "session-\(id)"
        case .routine(let id, _): return "routine-\(id)"
        }
    }
}

public enum SearchMatcher {
    /// Texte comparable : sans accents, sans casse, espaces réduits.
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Score d'un texte pour une requête : 3 = commence par, 2 = un mot commence par, 1 = contient, nil = non.
    /// Tous les mots de la requête doivent être présents.
    public static func score(_ text: String, query: String) -> Int? {
        let haystack = normalize(text)
        let needle = normalize(query)
        guard !needle.isEmpty else { return nil }
        let words = needle.split(separator: " ").map(String.init)
        guard words.allSatisfy({ haystack.contains($0) }) else { return nil }
        if haystack.hasPrefix(needle) { return 3 }
        let tokens = haystack.split(separator: " ").map(String.init)
        if tokens.contains(where: { $0.hasPrefix(words[0]) }) { return 2 }
        return 1
    }

    /// Les éléments qui correspondent, les meilleurs d'abord (à score égal, ordre alphabétique).
    public static func rank<T>(_ items: [T], query: String, limit: Int = 8, text: (T) -> String) -> [T] {
        var scored: [(item: T, score: Int, name: String)] = []
        for item in items {
            let name = text(item)
            guard let s = score(name, query: query) else { continue }
            scored.append((item: item, score: s, name: normalize(name)))
        }
        let sorted = scored.sorted { a, b in a.score == b.score ? a.name < b.name : a.score > b.score }
        return sorted.prefix(limit).map { $0.item }
    }
}

/// La recherche globale : exercices du catalogue, séances passées et programmes (lecture seule, cache hors ligne).
@MainActor
@Observable
public final class GlobalSearchModel {
    public var query = ""
    public private(set) var exercises: [Exercise] = []
    /// Chaque exercice n'est préparé pour la recherche qu'une fois.
    @ObservationIgnored private var searchEntries: [String: ExerciseSearch.Entry] = [:]
    public private(set) var sessions: [WorkoutSession] = []
    /// La meilleure série de la dernière séance de chaque exercice.
    public private(set) var lastSets: [String: WorkoutSet] = [:]
    public private(set) var routines: [Routine] = []
    public private(set) var isLoading = false
    public private(set) var isStale = false

    @ObservationIgnored private let context: FadioContext
    @ObservationIgnored private var loaded = false

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        guard !loaded else { return }
        isLoading = true
        defer { isLoading = false }
        let reader = context.reader
        async let exercisesResult: Fresh<ExerciseCatalogPage>? = try? reader.fetch(Endpoints.exercises(ExerciseCatalogModel.fullQuery))
        async let sessionsResult: Fresh<WorkoutSessionPage>? = try? reader.fetch(
            Endpoints.workoutSessions(WorkoutSessionQuery(status: .completed, limit: 60)))
        async let routinesResult: Fresh<RoutineList>? = try? reader.fetch(Endpoints.routines())
        let e = await exercisesResult
        let s = await sessionsResult
        let r = await routinesResult
        if let e {
            searchEntries = [:]
            exercises = e.value.exercises.filter { !$0.isArchived }
        }
        if let s {
            sessions = s.value.sessions.sorted { ($0.entryDate ?? "") > ($1.entryDate ?? "") }
            lastSets = Self.lastSets(in: sessions)
        }
        if let r { routines = r.value.routines.filter { !$0.isArchived } }
        isStale = (e?.isStale ?? false) || (s?.isStale ?? false)
        loaded = e != nil || s != nil || r != nil
    }

    /// `sessions` : les plus récentes d'abord.
    static func lastSets(in sessions: [WorkoutSession]) -> [String: WorkoutSet] {
        var result: [String: WorkoutSet] = [:]
        for session in sessions {
            for exercise in session.exercises ?? [] {
                guard let id = exercise.exerciseId, result[id] == nil else { continue }
                let done = (exercise.sets ?? []).filter { $0.completed != false && $0.isWarmup != true && $0.setType != "warmup" && ($0.reps ?? 0) > 0 }
                result[id] = done.max { ($0.weightKg ?? 0, $0.reps ?? 0) < ($1.weightKg ?? 0, $1.reps ?? 0) }
            }
        }
        return result
    }

    private func entry(_ exercise: Exercise) -> ExerciseSearch.Entry {
        if let known = searchEntries[exercise.id] { return known }
        let entry = ExerciseSearch.Entry(exercise)
        searchEntries[exercise.id] = entry
        return entry
    }

    public var exerciseHits: [SearchHit] { exerciseHits(for: query) }
    public var sessionHits: [SearchHit] { sessionHits(for: query) }
    public var routineHits: [SearchHit] { routineHits(for: query) }

    /// Les mêmes résultats pour l'onglet Recherche et pour le champ « Noter quelque chose ».
    public func exerciseHits(for query: String) -> [SearchHit] {
        ExerciseSearch.rank(exercises, query: ExerciseSearch.Query(query), limit: 8, prepared: { entry($0) }).map { (exercise: Exercise) -> SearchHit in
            let detail = [exercise.equipment, exercise.primaryMuscle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            return SearchHit.exercise(id: exercise.id, name: exercise.displayName ?? "", detail: detail.isEmpty ? nil : detail)
        }
    }

    /// Les séances dont le nom correspond, puis celles qui contiennent un exercice trouvé, les plus récentes d'abord.
    public func sessionHits(for query: String) -> [SearchHit] {
        let limit = 5
        let named = SearchMatcher.rank(sessions, query: query, limit: limit) { $0.name ?? "" }
        var hits = named.map { SearchHit.session(id: $0.id, name: $0.name ?? "", day: $0.entryDay, with: nil) }
        // Une ou deux lettres se trouvent dans presque toutes les séances.
        guard hits.count < limit, SearchMatcher.normalize(query).count >= 3 else { return hits }
        let known = Set(named.map(\.id))
        for session in sessions where !known.contains(session.id) && hits.count < limit {
            let match = session.sortedExercises.compactMap(\.name).first { (SearchMatcher.score($0, query: query) ?? 0) >= 2 }
            if let match { hits.append(.session(id: session.id, name: session.name ?? "", day: session.entryDay, with: match)) }
        }
        return hits
    }

    public func routineHits(for query: String) -> [SearchHit] {
        SearchMatcher.rank(routines, query: query, limit: 5) { $0.name ?? "" }.map { SearchHit.routine(id: $0.id, name: $0.name ?? "") }
    }

    /// Ce résultat répond-il vraiment à la recherche, ou par quelques lettres au milieu d'un mot ?
    public func isClose(_ hit: SearchHit, to query: String) -> Bool {
        let texts: [String]
        switch hit {
        case .exercise(let id, _, _):
            guard let exercise = exercises.first(where: { $0.id == id }) else { return false }
            return ExerciseSearch.isClose(entry(exercise), ExerciseSearch.Query(query))
        case .session(_, let name, _, let exercise): texts = [name, exercise ?? ""]
        case .routine(_, let name): texts = [name]
        }
        return texts.contains { (SearchMatcher.score($0, query: query) ?? 0) >= 2 }
    }

    public var hasQuery: Bool { !SearchMatcher.normalize(query).isEmpty }
}
