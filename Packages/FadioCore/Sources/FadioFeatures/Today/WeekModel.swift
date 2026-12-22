import Foundation
import Observation

/// Une journée de la semaine affichée : ce que l'API a enregistré, rien de recalculé.
public struct WeekDay: Equatable, Identifiable, Sendable {
    public let day: DayKey
    public var kcalIn: Double?
    public var balance: Double?
    public var weight: Double?
    public var steps: Double?
    public var water: Double?
    public var protein: Double?
    public var planned: [SessionRef]
    public var completed: [SessionRef]
    public var inProgress: [SessionRef]
    public var isToday: Bool
    public var isFuture: Bool

    public var id: DayKey { day }
    public var hasData: Bool { kcalIn != nil || weight != nil || steps != nil || !completed.isEmpty }

    /// Ce qui a été réussi ce jour-là, dans l'ordre d'affichage.
    public func achievements(goals: UserSettings?) -> [DayAchievement] {
        func reached(_ value: Double?, _ goal: Double?) -> Bool {
            guard let value, let goal, goal > 0 else { return false }
            return value >= goal
        }
        var result: [DayAchievement] = []
        if !completed.isEmpty { result.append(.workout) }
        // Le plan Facile n'a pas d'objectif de pas.
        if goals?.goalPlan?.level != "easy", reached(steps, goals?.stepGoal) { result.append(.steps) }
        if reached(water, goals?.hydrationGoal) { result.append(.water) }
        if reached(protein, goals?.proteinGoal) { result.append(.protein) }
        return result
    }
}

/// Un objectif réussi dans la journée (une icône dans la semaine).
public enum DayAchievement: String, CaseIterable, Hashable, Sendable {
    case workout, steps, water, protein
}

/// Une ligne du bilan chiffré de la semaine, comparée à la semaine d'avant.
public struct WeekStat: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case kcal, steps, water, workouts }

    public let kind: Kind
    /// Moyenne par jour noté ; nombre de séances pour `workouts`. Nil : rien de noté.
    public let value: Double?
    public let previous: Double?

    public var id: String { kind.rawValue }
    public var delta: Double? {
        guard let value, let previous else { return nil }
        return value - previous
    }

    public static func build(days: [WeekDay], previous: [WeekDay]) -> [WeekStat] {
        // La journée en cours n'est pas finie : elle tirerait les moyennes vers le bas.
        let finished = days.filter { !$0.isToday && !$0.isFuture }
        func average(_ list: [WeekDay], _ value: (WeekDay) -> Double?) -> Double? {
            let values = list.compactMap(value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        // Séances : au même jour de la semaine d'avant, sinon un mardi paraîtrait toujours en retard.
        let elapsed = days.filter { !$0.isFuture }.count
        let previousDone = previous.prefix(elapsed).reduce(0) { $0 + $1.completed.count }
        let hasPrevious = previous.contains { $0.hasData }
        return [
            WeekStat(kind: .kcal, value: average(finished) { $0.kcalIn }, previous: average(previous) { $0.kcalIn }),
            WeekStat(kind: .steps, value: average(finished) { $0.steps }, previous: average(previous) { $0.steps }),
            WeekStat(kind: .water, value: average(finished) { $0.water }, previous: average(previous) { $0.water }),
            WeekStat(kind: .workouts, value: Double(WeekBuilder.workoutCounts(days).done),
                     previous: hasPrevious ? Double(previousDone) : nil),
        ]
    }
}

public enum WeekBuilder {
    /// Les sept jours du lundi au dimanche, avec leurs entrées et séances.
    public static func build(weekStart: DayKey, today: DayKey, entries: [DayEntry], sessions: [WorkoutSession]) -> [WeekDay] {
        let byDay = Dictionary(entries.compactMap { e in e.day.map { ($0, e) } }, uniquingKeysWith: { first, _ in first })
        return (0..<7).map { offset in
            let day = weekStart.adding(days: offset)
            let entry = byDay[day]
            let daySessions = sessions.filter { $0.entryDay == day }
            func refs(_ status: WorkoutStatus) -> [SessionRef] {
                daySessions.filter { $0.statusValue == status }.map { SessionRef(id: $0.id, name: $0.name) }
            }
            // Un 0 en base veut dire « rien de noté » : la ligne du jour ne montre ni « 0 kcal », ni « 0 kg », ni « 0 pas ».
            return WeekDay(day: day, kcalIn: MeasuredValues.present(entry?.kcalIn), balance: entry?.balance,
                           weight: MeasuredValues.present(entry?.weight), steps: MeasuredValues.present(entry?.steps),
                           water: MeasuredValues.present(entry?.water), protein: MeasuredValues.present(entry?.p),
                           planned: refs(.planned), completed: refs(.completed), inProgress: refs(.inProgress),
                           isToday: day == today, isFuture: day > today)
        }
    }

    /// Les séances faites et prévues de la semaine (compteurs d'affichage).
    public static func workoutCounts(_ days: [WeekDay]) -> (done: Int, planned: Int) {
        (days.reduce(0) { $0 + $1.completed.count }, days.reduce(0) { $0 + $1.planned.count + $1.inProgress.count })
    }
}

/// L'état du bilan de la semaine.
public enum InsightState: Equatable, Sendable {
    case idle
    case loading
    case available(Insight)
    /// Pas encore de bilan ; on peut le demander.
    case none(canGenerate: Bool)
    case generating
    /// Le compte n'a pas de clé OpenAI : le bilan rédigé n'est pas possible.
    case needsOpenAIKey
    case failed(APIError)
}

/// L'onglet Semaine : les sept jours, le plan, le bilan, le focus et les buts du mois.
@MainActor
@Observable
public final class WeekModel {
    public private(set) var weekStart: DayKey
    public private(set) var days: Loadable<[WeekDay]> = .idle
    /// Les sept jours d'avant, pour la comparaison (vide tant qu'ils ne sont pas lus).
    public private(set) var previousDays: [WeekDay] = []
    public private(set) var settings: UserSettings?
    public private(set) var routines: [Routine] = []
    public private(set) var insight: InsightState = .idle
    public private(set) var monthFocus: String?
    public private(set) var monthGoals: [MonthGoalItem] = []
    public private(set) var hasOpenAIKey: Bool?
    public private(set) var writeError: APIError?

    @ObservationIgnored public let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
        self.weekStart = context.weekStart(containing: context.today)
    }

    public var stats: [WeekStat] { WeekStat.build(days: days.value ?? [], previous: previousDays) }

    public var weekEnd: DayKey { weekStart.adding(days: 6) }
    public var isCurrentWeek: Bool { weekStart == context.weekStart(containing: context.today) }
    public var month: MonthKey { MonthKey(isCurrentWeek ? context.today : weekStart) }
    /// Le bilan porte sur la semaine affichée si elle est passée, sinon sur la semaine précédente.
    public var insightWeekStart: DayKey { isCurrentWeek ? weekStart.adding(days: -7) : weekStart }

    public func previousWeek() async { await show(weekStart.adding(days: -7)) }
    public func nextWeek() async {
        guard !isCurrentWeek else { return }
        await show(weekStart.adding(days: 7))
    }

    public func show(_ start: DayKey) async {
        weekStart = context.weekStart(containing: start)
        days = .idle
        previousDays = []
        insight = .idle
        await load()
    }

    public func load() async {
        let reader = context.reader
        let start = weekStart, end = weekEnd, today = context.today
        let previousStart = start.adding(days: -7)
        days.startLoading()
        if case .idle = insight { insight = .loading }

        async let entriesResult = reader.load(Endpoints.entries(from: previousStart, to: end), previous: Loadable<LenientList<DayEntry>>.idle,
                                              as: LenientList<DayEntry>.self)
        async let sessionsResult: Fresh<WorkoutSessionPage>? = try? reader.fetch(
            Endpoints.workoutSessions(WorkoutSessionQuery(from: previousStart, to: end, limit: 100)))
        async let settingsResult: Fresh<UserSettings>? = try? reader.fetch(Endpoints.settings())
        async let routinesResult: Fresh<RoutineList>? = try? reader.fetch(Endpoints.routines())
        async let insightResult = reader.load(Endpoints.insights(periodType: .weekly, periodStart: insightWeekStart, limit: 1),
                                              previous: Loadable<LooseList<Insight>>.idle, as: LooseList<Insight>.self)
        let month = self.month
        async let focusResult: Fresh<MonthFocus>? = try? reader.fetch(Endpoints.monthFocus(month))
        async let goalsResult: Fresh<MonthGoalsList>? = try? reader.fetch(Endpoints.monthGoals([month]))

        let entries = await entriesResult
        let sessions = await sessionsResult
        guard start == weekStart else { return }
        switch entries {
        case .loaded(let list, let stale):
            days = .loaded(WeekBuilder.build(weekStart: start, today: today, entries: list.items,
                                             sessions: sessions?.value.sessions ?? []), isStale: stale || (sessions?.isStale ?? true))
            previousDays = WeekBuilder.build(weekStart: previousStart, today: today, entries: list.items,
                                             sessions: sessions?.value.sessions ?? [])
        case .failed(let error, _):
            days = .failed(error, previous: days.value)
        case .idle, .loading:
            break
        }
        if let fresh = await settingsResult { settings = fresh.value }
        if let fresh = await routinesResult { routines = fresh.value.routines.filter { !$0.isArchived } }
        if let fresh = await focusResult { monthFocus = fresh.value.focus }
        if let fresh = await goalsResult { monthGoals = fresh.value.goals(for: month)?.goals ?? [] }
        switch await insightResult {
        case .loaded(let list, _):
            if let first = list.items.first { insight = .available(first) } else { insight = .none(canGenerate: true) }
        case .failed(let error, _):
            insight = error.isTemporary ? .none(canGenerate: false) : .failed(error)
        case .idle, .loading:
            break
        }
    }

    /// Vérifie, sans rien garder sur le disque, que le compte a une clé OpenAI.
    public func checkOpenAIKey() async {
        if let data: PrivateData = try? await context.reader.fetchLive(Endpoints.privateData()) {
            hasOpenAIKey = data.hasOpenAIKey
        }
    }

    /// Demande le bilan de la semaine (en ligne seulement).
    public func generateInsight() async {
        let start = insightWeekStart
        insight = .generating
        do {
            let result: GeneratedInsight = try await context.reader.fetchLive(
                Endpoints.generateInsight(periodType: .weekly, periodStart: start))
            if let generated = result.insight {
                insight = .available(generated)
            } else if let fresh: LooseList<Insight> = try? await context.reader.fetchLive(
                Endpoints.insights(periodType: .weekly, periodStart: start, limit: 1)), let first = fresh.items.first {
                insight = .available(first)
            } else {
                insight = .none(canGenerate: true)
            }
        } catch let error as APIError {
            insight = error.isAINotConfigured ? .needsOpenAIKey : .failed(error)
        } catch {
            insight = .failed(APIError(kind: .transport))
        }
    }

    /// Le focus du mois (texte libre), par la file.
    public func saveMonthFocus(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await context.writer.enqueue(Endpoints.setMonthFocus(trimmed, for: month), label: "monthFocus")
            monthFocus = trimmed.isEmpty ? nil : trimmed
            writeError = nil
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }

    /// Coche ou décoche un but du mois (toute la liste repart, comme l'API l'attend).
    public func toggleGoal(at index: Int) async {
        guard monthGoals.indices.contains(index) else { return }
        var goals = monthGoals
        goals[index].done = !(goals[index].done ?? false)
        await saveGoals(goals)
    }

    public func addGoal(_ label: String) async {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await saveGoals(monthGoals + [MonthGoalItem(label: trimmed, done: false)])
    }

    public func removeGoal(at index: Int) async {
        guard monthGoals.indices.contains(index) else { return }
        var goals = monthGoals
        goals.remove(at: index)
        await saveGoals(goals)
    }

    private func saveGoals(_ goals: [MonthGoalItem]) async {
        do {
            try await context.writer.enqueue(Endpoints.setMonthGoals(goals, for: month), label: "monthGoals")
            monthGoals = goals
            writeError = nil
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }
}
