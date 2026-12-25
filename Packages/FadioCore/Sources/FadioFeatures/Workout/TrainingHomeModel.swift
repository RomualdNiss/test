import Foundation
import Observation

/// L'onglet Entraînement (refonte, lot 3) : séance du jour, semaine, charge, records, dernières séances.
/// Lit l'API ; chaque bloc se charge seul et garde sa dernière valeur hors ligne.
@MainActor
@Observable
public final class TrainingHomeModel {
    public private(set) var routines: Loadable<[Routine]> = .idle
    public private(set) var weekSessions: Loadable<[WorkoutSession]> = .idle
    public private(set) var recent: Loadable<[WorkoutSession]> = .idle
    public private(set) var records: Loadable<[PersonalRecord]> = .idle
    public private(set) var loadSummary: Loadable<LoadSummary> = .idle
    /// Ce que chaque dernière séance a travaillé, lu après le reste.
    public private(set) var focus: [String: SessionFocus] = [:]

    /// Les séances des six dernières semaines, avec leurs exercices : lues seulement par les écrans qui s'en servent.
    public private(set) var history: Loadable<[WorkoutSession]> = .idle
    /// Les 7 derniers jours par muscle ; nil tant que rien n'est lu.
    public private(set) var muscleWeek: MuscleWeek?
    public private(set) var stalls: [StalledExercise] = []

    /// Nombre de semaines de la courbe de volume.
    public static let volumeWeeks = 8
    public static let recentCount = 5

    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public var today: DayKey { context.today }
    public var weekStart: DayKey { context.weekStart(containing: context.today) }

    public func load() async {
        routines.startLoading()
        weekSessions.startLoading()
        recent.startLoading()
        records.startLoading()
        loadSummary.startLoading()
        let reader = context.reader
        let start = weekStart
        let weekQuery = WorkoutSessionQuery(view: .summary, from: start, to: start.adding(days: 6), limit: 50)
        let recentQuery = WorkoutSessionQuery(view: .summary, status: .completed, limit: Self.recentCount)
        let loadFrom = start.adding(days: -7 * (Self.volumeWeeks - 1))
        let earliest = min(loadFrom, today.adding(days: -27))

        let routineList: Loadable<RoutineList> = await reader.load(Endpoints.routines(), previous: routines.map { RoutineList(routines: $0) })
        routines = routineList.map(\.routines)
        let week: Loadable<WorkoutSessionPage> = await reader.load(Endpoints.workoutSessions(weekQuery), previous: weekSessions.map { WorkoutSessionPage(sessions: $0) })
        weekSessions = week.map(\.sessions)
        let last: Loadable<WorkoutSessionPage> = await reader.load(Endpoints.workoutSessions(recentQuery), previous: recent.map { WorkoutSessionPage(sessions: $0) })
        recent = last.map(\.sessions)
        let prs: Loadable<PersonalRecordList> = await reader.load(Endpoints.personalRecords(limit: 30), previous: records.map { PersonalRecordList(records: $0) })
        records = prs.map(\.records)
        loadSummary = await reader.load(Endpoints.loadSummary(from: earliest, to: today), previous: loadSummary)
    }

    public func loadFocus() async {
        focus.merge(await SessionFocus.load((recent.value ?? []).filter { focus[$0.id] == nil }, reader: context.reader)) { $1 }
    }

    public func loadHistory() async {
        history.startLoading()
        let day = today
        let query = WorkoutSessionQuery(view: .full, status: .completed, from: day.adding(days: 1 - LoadTrend.windowDays), to: day,
                                        limit: WorkoutSessionQuery.maximumLimit)
        let page: Loadable<WorkoutSessionPage> = await context.reader.load(Endpoints.workoutSessions(query),
                                                                          previous: history.map { WorkoutSessionPage(sessions: $0) })
        history = page.map(\.sessions)
        guard let sessions = history.value else { return }
        muscleWeek = MuscleWeek(sessions: sessions, today: day)
        stalls = StalledExercise.list(sessions, today: day)
    }

    /// Vrai si un bloc montre des données gardées (hors ligne).
    public var isStale: Bool {
        routines.isStale || weekSessions.isStale || recent.isStale || records.isStale || loadSummary.isStale
    }

    /// Vrai tant que rien n'est encore arrivé.
    public var isFirstLoad: Bool {
        guard routines.value == nil, weekSessions.value == nil else { return false }
        if case .failed = routines { return false }
        return true
    }

    public var todayTraining: TodayTraining {
        TodayTraining.pick(today: today, sessions: weekSessions.value ?? [], routines: visibleRoutines, recent: recent.value ?? [])
    }

    /// La dernière séance terminée aujourd'hui, quand plus rien n'est prévu ni en cours.
    public var doneToday: WorkoutSession? {
        switch todayTraining {
        case .inProgress, .planned: return nil
        case .nextRoutineDay, .nothingPlanned:
            return TodayTraining.lastDone(on: today, sessions: weekSessions.value ?? [])
        }
    }

    public var visibleRoutines: [Routine] { (routines.value ?? []).filter { !$0.isArchived } }

    /// Le programme suivi (le premier non archivé).
    public var currentRoutine: Routine? { visibleRoutines.first }

    public var week: [TrainingWeekDay] {
        TrainingWeekDay.week(from: weekStart, today: today, sessions: weekSessions.value ?? [])
    }

    /// Les séances faites et prévues de la semaine.
    public var weekCounts: (done: Int, planned: Int) {
        let days = week
        let done = days.filter { $0.state == .done }.count
        return (done, done + days.filter { $0.state == .planned }.count)
    }

    public func trainingLoad(metric: LoadMetric = .volume) -> TrainingLoad? {
        guard let summary = loadSummary.value else { return nil }
        return TrainingLoad(summary: summary, today: today, metric: metric)
    }

    public func weeklyVolume(metric: LoadMetric = .volume) -> [WeeklyVolume] {
        guard let summary = loadSummary.value else { return [] }
        return WeeklyVolume.series(summary, currentWeekStart: weekStart, count: Self.volumeWeeks, metric: metric)
    }

    /// Les records les plus récents, un par exercice.
    public var latestRecords: [PersonalRecord] {
        var seen = Set<String>()
        var result: [PersonalRecord] = []
        let sorted = (records.value ?? []).sorted { ($0.achievedAt ?? "") > ($1.achievedAt ?? "") }
        for record in sorted {
            let key = record.exerciseId ?? record.id
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(record)
        }
        return result
    }

    /// Le volume d'une séance d'après la charge (si le serveur l'a comptée).
    public func volume(ofSession id: String) -> Double? {
        loadSummary.value?.sessions.first { $0.sessionId == id }?.volumeKg
    }

    /// Les séries de travail d'une séance d'après la charge.
    public func workSets(ofSession id: String) -> Int? {
        (loadSummary.value?.sessions.first { $0.sessionId == id }?.sets).map { Int($0) }
    }
}
