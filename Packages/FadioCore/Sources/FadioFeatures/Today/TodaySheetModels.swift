import Foundation
import Observation

/// Les récipients proposés dans la feuille Eau.
public enum WaterVessel: CaseIterable, Sendable {
    case cup, glass, flask, bottle

    public var milliliters: Int {
        switch self {
        case .cup: return 150
        case .glass: return 250
        case .flask: return 500
        case .bottle: return 1000
        }
    }
}

/// La quantité d'eau à ajouter et l'objectif, réglés dans la feuille Eau.
public enum WaterPresets {
    /// Un cran de 50 ml, calé sur les multiples de 50 (330 → 350 ou 300), entre 50 ml et le maximum.
    public static func stepped(milliliters: Double, up: Bool) -> Double {
        let steps = milliliters / 50
        let next = up ? steps.rounded(.down) + 1 : steps.rounded(.up) - 1
        return min(max(next * 50, 50), BarParser.maxWaterLiters * 1000)
    }

    /// Un cran de 0,25 L pour l'objectif, entre 0,5 et 10 L.
    public static func steppedGoal(liters: Double, up: Bool) -> Double {
        let steps = liters / 0.25
        let next = up ? steps.rounded(.down) + 1 : steps.rounded(.up) - 1
        return min(max(next * 0.25, 0.5), 10)
    }

    /// Une saisie libre en millilitres, validée (1 ml … 5 L).
    public static func liters(fromMilliliters text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let ml = Double(cleaned), ml > 0, ml <= BarParser.maxWaterLiters * 1000 else { return nil }
        return BarParser.rounded(ml / 1000, places: 3)
    }
}

/// Lecture d'un poids saisi (« 82,4 »), validé.
public enum WeightInput {
    public static func kilograms(from text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let kg = Double(cleaned), BarParser.weightRange.contains(kg) else { return nil }
        return BarParser.rounded(kg, places: 2)
    }
}

/// L'objectif d'hydratation (lecture, modification par la file).
@MainActor
@Observable
public final class HydrationGoalModel {
    public private(set) var goal: Loadable<Double?> = .idle
    public private(set) var writeError: APIError?
    @ObservationIgnored private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        let previous = goal.value
        goal.startLoading()
        let result = await context.reader.load(Endpoints.hydrationGoal(), previous: Loadable<HydrationGoal>.idle, as: HydrationGoal.self)
        switch result {
        case .loaded(let value, let stale): goal = .loaded(value.goal, isStale: stale)
        case .failed(let error, _): goal = .failed(error, previous: previous)
        case .idle, .loading: break
        }
    }

    public func set(liters: Double) async {
        guard liters > 0, liters <= 10 else { return }
        do {
            try await context.writer.enqueue(Endpoints.setHydrationGoal(liters: liters), label: "hydrationGoal")
            goal = .loaded(liters, isStale: false)
            writeError = nil
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }
}


/// Un brouillon préparé par ChatGPT : on le lit, puis on le valide ou le refuse (en ligne).
@MainActor
@Observable
public final class DraftModel {
    public enum Outcome: Equatable, Sendable {
        case approved, declined
    }

    public let id: String
    public private(set) var draft: Loadable<ChatGPTDraft> = .idle
    public private(set) var isSending = false
    public private(set) var outcome: Outcome?
    public private(set) var error: APIError?

    @ObservationIgnored private let context: FadioContext
    @ObservationIgnored private let memory: TodayMemory
    @ObservationIgnored private let userId: String?

    public init(id: String, context: FadioContext, memory: TodayMemory, userId: String?) {
        self.id = id
        self.context = context
        self.memory = memory
        self.userId = userId
    }

    /// Lu sans cache : un brouillon peut expirer, et il ne doit pas traîner sur le disque.
    public func load() async {
        draft.startLoading()
        memory.addPendingDraft(id)
        do {
            let value: ChatGPTDraft = try await context.reader.fetchLive(Endpoints.chatGPTDraft(id: id))
            draft = .loaded(value, isStale: false)
            if let status = value.status, status != "pending" { memory.removePendingDraft(id) }
        } catch let error as APIError {
            draft = .failed(error, previous: draft.value)
            if error.kind == .notFound { memory.removePendingDraft(id) }
        } catch {
            draft = .failed(APIError(kind: .transport), previous: draft.value)
        }
    }

    /// Le brouillon est-il pour ce compte, et encore valable ?
    public var canDecide: Bool {
        guard let value = draft.value, value.fingerprint != nil, value.belongs(to: userId) else { return false }
        if let status = value.status, status != "pending" { return false }
        return outcome == nil
    }

    public var belongsToAnotherAccount: Bool {
        guard let value = draft.value else { return false }
        return !value.belongs(to: userId)
    }

    public func decide(approve: Bool) async {
        guard canDecide, let value = draft.value, let decision = ChatGPTDraftDecision(draft: value, approved: approve) else { return }
        // Seule la confirmation existe sur le serveur. Ignorer reste local.
        guard approve else {
            memory.removePendingDraft(id)
            outcome = .declined
            error = nil
            return
        }
        isSending = true
        defer { isSending = false }
        do {
            _ = try await context.reader.sendLive(Endpoints.decideChatGPTDraft(decision))
            outcome = .approved
            error = nil
            memory.removePendingDraft(id)
        } catch let apiError as APIError {
            error = apiError
        } catch {
            self.error = APIError(kind: .transport)
        }
    }

    /// Un résumé lisible du contenu : nom et exercices, si le brouillon les donne.
    public var preview: DraftPreview? { draft.value.map(DraftPreview.init(draft:)) }
}

/// Ce qu'on montre d'un brouillon ChatGPT (sa forme n'est pas documentée : lecture prudente).
public struct DraftPreview: Equatable, Sendable {
    public var title: String?
    public var lines: [String]

    public init(draft: ChatGPTDraft) {
        let object = draft.payload?.todayObject ?? [:]
        let nested = object["workout"]?.todayObject ?? object["routine"]?.todayObject ?? object
        title = nested["name"]?.todayString ?? nested["title"]?.todayString
        var lines: [String] = []
        let exercises = nested["exercises"]?.todayArray ?? []
        for exercise in exercises.prefix(30) {
            guard let obj = exercise.todayObject else { continue }
            let name = obj["name"]?.todayString ?? obj["exerciseName"]?.todayString ?? obj["exercise"]?.todayObject?["name"]?.todayString
            if let name { lines.append(name) }
        }
        if lines.isEmpty {
            for day in (nested["days"]?.todayArray ?? []).prefix(14) {
                if let name = day.todayObject?["name"]?.todayString { lines.append(name) }
            }
        }
        self.lines = lines
    }
}

/// Les incohérences : liste, résoudre, reporter, recalculer.
@MainActor
@Observable
public final class DataQualityModel {
    public private(set) var issues: Loadable<[DataQualityIssue]> = .idle
    public private(set) var isRefreshing = false
    public private(set) var writeError: APIError?
    @ObservationIgnored private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        issues.startLoading()
        issues = await context.reader.load(Endpoints.dataQualityIssues(status: .open, days: 60, refresh: false, limit: 100),
                                           previous: issues.map { LooseList(items: $0) }, as: LooseList<DataQualityIssue>.self)
            .map { $0.items.filter { ($0.statusValue ?? .open) == .open && $0.isUserFacing } }
    }

    /// « La valeur est juste » : l'utilisateur confirme. La même détection ne revient plus (le serveur garde
    /// un report en cours tel quel et ne la recrée pas à côté).
    public func confirm(_ id: String) async {
        let never = DayKey("2099-12-31") ?? context.today.adding(days: 36_500)
        do {
            try await context.writer.enqueue(Endpoints.snoozeDataQualityIssue(id: id, until: never),
                                             label: "dataQuality.confirm")
            remove(id)
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }

    /// Demande au serveur de recalculer (en ligne), puis relit.
    public func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            _ = try await context.reader.sendLive(Endpoints.refreshDataQuality())
            writeError = nil
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
        await load()
    }

    public func resolve(_ id: String, note: String? = nil) async {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await context.writer.enqueue(Endpoints.resolveDataQualityIssue(id: id, note: (trimmed?.isEmpty ?? true) ? nil : trimmed),
                                             label: "dataQuality.resolve")
            remove(id)
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }

    /// Reporte de `days` jours (7 par défaut).
    public func snooze(_ id: String, days: Int = 7) async {
        do {
            try await context.writer.enqueue(Endpoints.snoozeDataQualityIssue(id: id, until: context.today.adding(days: days)),
                                             label: "dataQuality.snooze")
            remove(id)
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
        }
    }

    private func remove(_ id: String) {
        writeError = nil
        if let current = issues.value {
            issues = .loaded(current.filter { $0.id != id }, isStale: issues.isStale)
        }
    }
}

/// Les bilans : la liste, ou celui d'une période.
@MainActor
@Observable
public final class InsightsModel {
    public private(set) var insights: Loadable<[Insight]> = .idle
    public private(set) var generation: InsightState = .idle
    @ObservationIgnored private let context: FadioContext
    @ObservationIgnored private let memory: TodayMemory
    public let periodStart: DayKey?

    public init(context: FadioContext, memory: TodayMemory, periodStart: DayKey?) {
        self.context = context
        self.memory = memory
        self.periodStart = periodStart
    }

    public func load() async {
        insights.startLoading()
        insights = await context.reader.load(Endpoints.insights(periodStart: periodStart, limit: periodStart == nil ? 12 : 2),
                                             previous: insights.map { LooseList(items: $0) }, as: LooseList<Insight>.self)
            .map(\.items)
        for insight in insights.value ?? [] { memory.markInsightSeen(insight.id) }
    }

    /// Le bilan de la semaine précédente (lundi → dimanche), à générer s'il manque.
    public var lastWeekStart: DayKey { context.weekStart(containing: context.today).adding(days: -7) }

    public func generate(periodType: InsightPeriodType = .weekly, periodStart: DayKey? = nil) async {
        generation = .generating
        do {
            let result: GeneratedInsight = try await context.reader.fetchLive(
                Endpoints.generateInsight(periodType: periodType, periodStart: periodStart ?? self.periodStart ?? lastWeekStart))
            if let insight = result.insight { generation = .available(insight) } else { generation = .idle }
            await load()
        } catch let error as APIError {
            generation = error.isAINotConfigured ? .needsOpenAIKey : .failed(error)
        } catch {
            generation = .failed(APIError(kind: .transport))
        }
    }
}

// Lecture prudente d'un JSON libre (noms préfixés pour ne pas entrer en conflit avec d'autres domaines).
extension JSONValue {
    var todayObject: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var todayArray: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var todayString: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        default: return nil
        }
    }
}
