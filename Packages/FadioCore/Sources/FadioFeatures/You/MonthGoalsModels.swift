import Foundation
import Observation

// « Mon mois » du profil : le récap du mois et ses objectifs (lot Profil de la refonte).
// Le serveur garde les objectifs ; il ne calcule pas le récap : comme l'app web (src/lib/recapStats.js
// et src/lib/monthGoals.js), l'app le lit dans le journal et les séances du mois, pour l'affichage.

// MARK: Récap du mois

public struct MonthRecap: Equatable, Sendable {
    public var month: MonthKey
    /// Les jours comptés (jusqu'à aujourd'hui pour le mois en cours).
    public var days: Int
    public var sessions: Int
    /// Jours avec au moins une séance.
    public var activeDays: Int
    public var durationMin: Double
    /// Moyenne des jours renseignés (un jour sans pas n'est pas un jour à 0 pas).
    public var stepsAvg: Double?
    /// Calories mangées, en moyenne.
    public var kcalInAvg: Double?
    /// Calories dépensées (métabolisme, activité et digestion), en moyenne.
    public var kcalOutAvg: Double? = nil
    public var weightStart: Double?
    public var weightEnd: Double?
    /// Plus longue suite de jours consécutifs avec une séance.
    public var longestStreak: Int
    /// Jours où quelque chose a été noté.
    public var loggedDays: Int

    public var weightDelta: Double? {
        guard let weightStart, let weightEnd else { return nil }
        return weightEnd - weightStart
    }

    /// La valeur d'une métrique « auto » des objectifs du mois ; nil si l'app ne la mesure pas.
    public func value(for metric: String?) -> Double? {
        switch metric {
        case "sessions": return Double(sessions)
        case "activeDays": return Double(activeDays)
        case "durationHours": return (durationMin / 60 * 10).rounded() / 10
        case "streak": return Double(longestStreak)
        case "stepsAvg": return stepsAvg
        case "kcalInAvg": return kcalInAvg
        case "weightEnd": return weightEnd
        default: return nil
        }
    }
}

public enum MonthRecapBuilder {
    /// Le récap d'un mois, jusqu'à `lastDay` inclus (aujourd'hui pour le mois en cours).
    public static func build(month: MonthKey, entries: [DayEntry], sessions: [WorkoutSession], lastDay: DayKey,
                             context: FadioContext) -> MonthRecap {
        let days = DayMath.days(of: month).filter { $0 <= lastDay }
        let sessionsByDay = WorkoutDays.byDay(sessions, context: context)
        var entryByDay: [DayKey: DayEntry] = [:]
        for entry in entries {
            if let day = entry.day, MonthKey(day) == month { entryByDay[day] = entry }
        }
        var recap = MonthRecap(month: month, days: days.count, sessions: 0, activeDays: 0, durationMin: 0, stepsAvg: nil,
                               kcalInAvg: nil, weightStart: nil, weightEnd: nil, longestStreak: 0, loggedDays: 0)
        var steps: [Double] = []
        var kcal: [Double] = []
        var burned: [Double] = []
        var run = 0
        for day in days {
            let entry = entryByDay[day]
            var count = sessionsByDay[day]?.count ?? 0
            var minutes = (sessionsByDay[day] ?? []).reduce(0.0) { $0 + ($1.durationSec ?? 0) / 60 }
            // Le journal ne prend le relais que si aucune séance n'est enregistrée ce jour-là.
            if count == 0, let entry, EntryContent.hasWorkout(entry) {
                count = 1
                minutes = entry.sessionDurationMin ?? 0
            }
            recap.sessions += count
            recap.durationMin += minutes
            if count > 0 {
                recap.activeDays += 1
                run += 1
                recap.longestStreak = max(recap.longestStreak, run)
            } else {
                run = 0
            }
            guard let entry else { continue }
            if EntryContent.hasContent(entry) { recap.loggedDays += 1 }
            guard entry.excludeFromStats != true else { continue }
            if let value = entry.steps, value > 0 { steps.append(value) }
            if let value = entry.kcalIn, value > 0 { kcal.append(value) }
            if let value = entry.kcalOut, value > 0 { burned.append(value) }
            if let weight = entry.weight, weight > 0 {
                if recap.weightStart == nil { recap.weightStart = weight }
                recap.weightEnd = weight
            }
        }
        recap.durationMin = recap.durationMin.rounded()
        recap.stepsAvg = steps.isEmpty ? nil : (steps.reduce(0, +) / Double(steps.count)).rounded()
        recap.kcalInAvg = kcal.isEmpty ? nil : (kcal.reduce(0, +) / Double(kcal.count)).rounded()
        recap.kcalOutAvg = burned.isEmpty ? nil : (burned.reduce(0, +) / Double(burned.count)).rounded()
        return recap
    }
}

// MARK: Objectifs : évaluation

public enum MonthGoalStatus: String, Equatable, Sendable {
    case achieved, partial, missed
    /// Le mois est fini, il manque la réponse de l'utilisateur.
    case pending
    /// Le mois n'est pas fini.
    case inProgress
}

public struct MonthGoalEvaluation: Equatable, Sendable {
    public var status: MonthGoalStatus
    public var value: Double?
    public var target: Double?
    /// Avancement de 0 à 1 (la barre sous l'objectif).
    public var progress: Double
}

public struct MonthGoalSummary: Equatable, Sendable {
    public var total = 0
    public var achieved = 0
    public var partial = 0
    public var missed = 0
    public var pending = 0
    public var inProgress = 0
    /// Objectifs atteints, ou en avance sur le calendrier du mois.
    public var onTrack = 0
    /// Un partiel compte pour moitié.
    public var score: Double { Double(achieved) + Double(partial) * 0.5 }
}

public enum MonthGoalRules {
    /// Atteint, partiel ou manqué d'après une valeur et une cible (même règle que l'app web :
    /// 75 % pour « au moins », 3 % de marge pour « au plus »).
    public static func outcome(value: Double?, target: Double?, direction: MonthGoal.Direction) -> MonthGoal.Outcome? {
        guard let value, let target else { return nil }
        switch direction {
        case .atMost:
            if value <= target { return .achieved }
            return value <= target * 1.03 ? .partial : .missed
        case .atLeast:
            if target <= 0 || value >= target { return .achieved }
            return value / target >= 0.75 ? .partial : .missed
        }
    }

    public static func progress(value: Double?, target: Double?, direction: MonthGoal.Direction) -> Double {
        guard let value, let target else { return 0 }
        switch direction {
        case .atMost:
            if value <= target { return 1 }
            return value > 0 ? min(max(target / value, 0), 1) : 0
        case .atLeast:
            if target <= 0 { return 1 }
            return min(max(value / target, 0), 1)
        }
    }

    public static func evaluate(_ goal: MonthGoal, recap: MonthRecap?, finished: Bool) -> MonthGoalEvaluation {
        switch goal.kind {
        case .auto:
            // Bilan validé : on relit la valeur figée, pas les données du jour.
            let frozen = goal.outcomeValue != nil && goal.value != nil
            let value = frozen ? goal.value : recap?.value(for: goal.metric)
            let measured = outcome(value: value, target: goal.target, direction: goal.directionValue)
            let status: MonthGoalStatus
            if let manual = goal.outcomeValue {
                status = MonthGoalStatus(rawValue: manual.rawValue) ?? .missed
            } else if finished {
                status = measured.flatMap { MonthGoalStatus(rawValue: $0.rawValue) } ?? .missed
            } else {
                status = .inProgress
            }
            return MonthGoalEvaluation(status: status, value: value, target: goal.target,
                                       progress: progress(value: value, target: goal.target, direction: goal.directionValue))
        case .number:
            let measured = outcome(value: goal.value, target: goal.target, direction: goal.directionValue)
            let status = measured.flatMap { MonthGoalStatus(rawValue: $0.rawValue) } ?? (finished ? .pending : .inProgress)
            return MonthGoalEvaluation(status: status, value: goal.value, target: goal.target,
                                       progress: progress(value: goal.value, target: goal.target, direction: goal.directionValue))
        case .check:
            let status = goal.outcomeValue.flatMap { MonthGoalStatus(rawValue: $0.rawValue) } ?? (finished ? .pending : .inProgress)
            let progress: Double = goal.outcomeValue == .achieved ? 1 : goal.outcomeValue == .partial ? 0.5 : 0
            return MonthGoalEvaluation(status: status, value: nil, target: nil, progress: progress)
        }
    }

    /// « En bonne voie » : atteint, ou avancé au moins autant que le mois.
    public static func isOnTrack(_ evaluation: MonthGoalEvaluation, goal: MonthGoal, elapsed: Double) -> Bool {
        if evaluation.status == .achieved { return true }
        guard evaluation.status == .inProgress, goal.kind != .check, evaluation.value != nil else { return false }
        if goal.directionValue == .atMost { return evaluation.progress >= 1 }
        return evaluation.progress >= min(max(elapsed, 0), 1)
    }

    public static func summary(_ goals: [MonthGoal], recap: MonthRecap?, finished: Bool, elapsed: Double) -> MonthGoalSummary {
        var summary = MonthGoalSummary()
        for goal in goals {
            let evaluation = evaluate(goal, recap: recap, finished: finished)
            summary.total += 1
            switch evaluation.status {
            case .achieved: summary.achieved += 1
            case .partial: summary.partial += 1
            case .missed: summary.missed += 1
            case .pending: summary.pending += 1
            case .inProgress: summary.inProgress += 1
            }
            if isOnTrack(evaluation, goal: goal, elapsed: elapsed) { summary.onTrack += 1 }
        }
        return summary
    }

    /// Tri stable par priorité (principal, secondaire, bonus).
    public static func ordered(_ goals: [MonthGoal]) -> [MonthGoal] {
        let rank: [MonthGoal.Priority: Int] = [.primary: 0, .secondary: 1, .bonus: 2]
        return goals.enumerated().sorted { lhs, rhs in
            let a = rank[lhs.element.priorityValue] ?? 2, b = rank[rhs.element.priorityValue] ?? 2
            return a != b ? a < b : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Les objectifs non atteints d'un mois fini, remis à zéro avec de nouveaux identifiants.
    public static func carryOver(_ goals: [MonthGoal], recap: MonthRecap?, idPrefix: String) -> [MonthGoal] {
        goals.filter { evaluate($0, recap: recap, finished: true).status != .achieved }
            .enumerated()
            .map { item in
                var goal = item.element
                goal.id = "\(idPrefix)-\(item.offset + 1)"
                goal.outcome = nil
                goal.value = nil
                goal.note = nil
                return goal
            }
    }
}

// MARK: Modèle de l'écran

/// Les métriques que l'app sait mesurer seule pour un objectif « auto ».
public enum MonthGoalMetric: String, CaseIterable, Sendable {
    case sessions, activeDays, durationHours, streak, stepsAvg, kcalInAvg, weightEnd

    public var defaultDirection: MonthGoal.Direction {
        self == .weightEnd || self == .kcalInAvg ? .atMost : .atLeast
    }
}

@MainActor
@Observable
public final class MonthGoalsModel {
    public private(set) var document: Loadable<MonthGoalDocument> = .idle
    public private(set) var previousDocument: MonthGoalDocument?
    public private(set) var recap: MonthRecap?
    public private(set) var previousRecap: MonthRecap?
    public private(set) var isSaving = false
    public var writeError: APIError?

    public let month: MonthKey
    public let previousMonth: MonthKey
    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
        month = MonthKey(context.today)
        previousMonth = DayMath.previous(MonthKey(context.today))
    }

    /// La part du mois écoulée (aujourd'hui compris), de 0 à 1.
    public var elapsed: Double {
        let total = DayMath.days(of: month).count
        return total > 0 ? Double(context.today.day) / Double(total) : 0
    }

    public var goals: [MonthGoal] { MonthGoalRules.ordered(document.value?.goals ?? []) }

    public func evaluation(of goal: MonthGoal) -> MonthGoalEvaluation {
        MonthGoalRules.evaluate(goal, recap: recap, finished: false)
    }

    public func isOnTrack(_ goal: MonthGoal) -> Bool {
        MonthGoalRules.isOnTrack(evaluation(of: goal), goal: goal, elapsed: elapsed)
    }

    public var summary: MonthGoalSummary {
        MonthGoalRules.summary(document.value?.goals ?? [], recap: recap, finished: false, elapsed: elapsed)
    }

    /// Les objectifs du mois passé à reprendre (non atteints), s'il en reste et qu'ils ne sont pas déjà repris.
    public var carryOverCandidates: [MonthGoal] {
        let current = Set((document.value?.goals ?? []).map(\.title))
        return MonthGoalRules.carryOver(previousDocument?.goals ?? [], recap: previousRecap, idPrefix: "carry")
            .filter { !current.contains($0.title) }
    }

    public func load() async {
        document.startLoading()
        let reader = context.reader
        let today = context.today
        let from = DayMath.firstDay(of: previousMonth)
        let ctx = context
        async let docs: Loadable<MonthGoalDocumentList> = reader.load(Endpoints.monthGoals([previousMonth, month]), previous: .idle)
        async let entries: Loadable<LenientList<DayEntry>> = reader.load(Endpoints.entries(from: from, to: today), previous: .idle)
        async let sessions: Loadable<WorkoutSessionPage> = reader.load(
            Endpoints.workoutSessions(WorkoutSessionQuery(view: .summary, status: .completed, from: from, to: today,
                                                          limit: WorkoutSessionQuery.maximumLimit)),
            previous: .idle)
        let (d, e, s) = await (docs, entries, sessions)
        let entryList = e.value?.items ?? []
        let sessionList = s.value?.sessions ?? []
        if e.value != nil || s.value != nil {
            recap = MonthRecapBuilder.build(month: month, entries: entryList, sessions: sessionList, lastDay: today, context: ctx)
            previousRecap = MonthRecapBuilder.build(month: previousMonth, entries: entryList, sessions: sessionList,
                                                    lastDay: DayMath.lastDay(of: previousMonth), context: ctx)
        }
        switch d {
        case .loaded(let list, let stale):
            document = .loaded(list.document(for: month) ?? MonthGoalDocument(month: month), isStale: stale)
            previousDocument = list.document(for: previousMonth)
        case .failed(let error, _):
            document = .failed(error, previous: document.value)
        default:
            break
        }
    }

    // MARK: Gestes (file hors ligne, affichage optimiste)

    /// Dit si un objectif non chiffré est tenu (nil efface la réponse).
    public func setOutcome(_ goal: MonthGoal, _ outcome: MonthGoal.Outcome?, label: String? = nil) async {
        var goals = document.value?.goals ?? []
        guard let index = goals.firstIndex(where: { $0.id == goal.id }) else { return }
        goals[index].outcome = outcome?.rawValue
        await save(goals, label: label)
    }

    /// Ajoute un objectif : non chiffré (sans métrique ni cible) ou mesuré par l'app.
    @discardableResult
    public func add(title: String, priority: MonthGoal.Priority, metric: MonthGoalMetric?, target: Double?,
                    label: String? = nil) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let goal: MonthGoal
        if let metric {
            guard let target, target >= 0 else { return false }
            goal = MonthGoal(id: Self.newID(), title: trimmed, priority: priority, kind: .auto, metric: metric.rawValue,
                             target: target, direction: metric.defaultDirection)
        } else {
            guard !trimmed.isEmpty else { return false }
            goal = MonthGoal(id: Self.newID(), title: trimmed, priority: priority, kind: .check)
        }
        return await save((document.value?.goals ?? []) + [goal], label: label)
    }

    public func remove(_ goal: MonthGoal, label: String? = nil) async {
        await save((document.value?.goals ?? []).filter { $0.id != goal.id }, label: label)
    }

    /// Reprend les objectifs non atteints du mois passé.
    public func carryOver(label: String? = nil) async {
        let stamp = String(Int(context.now().timeIntervalSince1970), radix: 36)
        let carried = carryOverCandidates.enumerated().map { item -> MonthGoal in
            var goal = item.element
            goal.id = "carry-\(stamp)-\(item.offset + 1)"
            return goal
        }
        guard !carried.isEmpty else { return }
        await save((document.value?.goals ?? []) + carried, label: label)
    }

    @discardableResult
    private func save(_ goals: [MonthGoal], label: String?) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            try await context.writer.enqueue(try Endpoints.saveMonthGoalDocument(goals, for: month), label: label)
            var updated = document.value ?? MonthGoalDocument(month: month)
            updated.goals = goals
            document = .loaded(updated, isStale: document.isStale)
            return true
        } catch {
            writeError = (error as? APIError) ?? APIError(kind: .transport, detail: String(describing: error))
            return false
        }
    }

    private static func newID() -> String {
        "g-" + UUID().uuidString.prefix(8).lowercased()
    }
}
