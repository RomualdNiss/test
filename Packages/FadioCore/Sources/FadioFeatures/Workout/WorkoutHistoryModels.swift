import Foundation
import Observation

/// L'historique des séances terminées, page par page.
@MainActor
@Observable
public final class WorkoutHistoryModel {
    public private(set) var sessions: [WorkoutSession] = []
    public private(set) var state: Loadable<Void> = .idle
    public private(set) var hasMore = false
    public private(set) var isLoadingMore = false
    public private(set) var isStale = false
    /// Ce que chaque séance a travaillé, lu après la liste.
    public private(set) var focus: [String: SessionFocus] = [:]

    private let context: FadioContext
    private var nextCursor: String?
    public static let pageSize = 20

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        state = .loading(previous: sessions.isEmpty ? nil : ())
        do {
            let fresh: Fresh<WorkoutSessionPage> = try await context.reader.fetch(Endpoints.workoutSessions(query(cursor: nil)))
            sessions = fresh.value.sessions
            hasMore = fresh.value.hasMore && fresh.value.nextCursor != nil
            nextCursor = fresh.value.nextCursor
            isStale = fresh.isStale
            state = .loaded((), isStale: fresh.isStale)
        } catch {
            state = .failed(error as? APIError ?? APIError(kind: .transport), previous: sessions.isEmpty ? nil : ())
        }
    }

    public func loadMore() async {
        guard hasMore, !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let page: WorkoutSessionPage = try? await context.reader.fetchLive(Endpoints.workoutSessions(query(cursor: cursor))) else { return }
        let known = Set(sessions.map(\.id))
        sessions += page.sessions.filter { !known.contains($0.id) }
        hasMore = page.hasMore && page.nextCursor != nil
        nextCursor = page.nextCursor
    }

    public func loadFocus() async {
        focus.merge(await SessionFocus.load(sessions.filter { focus[$0.id] == nil }, reader: context.reader)) { $1 }
    }

    /// Les séances groupées par mois (le plus récent d'abord), pour l'affichage.
    public var byMonth: [(month: String, sessions: [WorkoutSession])] {
        var order: [String] = []
        var groups: [String: [WorkoutSession]] = [:]
        for session in sessions {
            let key = session.entryDay.map { String($0.rawValue.prefix(7)) } ?? ""
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(session)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    public func remove(_ session: WorkoutSession) async throws {
        try await context.writer.enqueue(Endpoints.deleteWorkoutSession(session.id), label: session.name)
        sessions.removeAll { $0.id == session.id }
    }

    private func query(cursor: String?) -> WorkoutSessionQuery {
        WorkoutSessionQuery(view: .summary, status: .completed, limit: Self.pageSize, cursor: cursor)
    }
}

/// Ce qu'une séance passée a travaillé, pour l'icône des listes.
public struct SessionFocus: Equatable, Sendable {
    public var muscles: [MuscleShare]
    public var isCardio: Bool

    /// La liste légère du serveur n'a pas les exercices : on relit les mêmes jours en entier, sans faire attendre la liste.
    /// Hors ligne ou en cas d'échec, les séances gardent simplement leur icône.
    static func load(_ sessions: [WorkoutSession], reader: CachingReader) async -> [String: SessionFocus] {
        let days = sessions.compactMap(\.entryDay)
        guard let from = days.min(), let to = days.max() else { return [:] }
        let query = WorkoutSessionQuery(view: .full, status: .completed, from: from, to: to, limit: WorkoutSessionQuery.maximumLimit)
        guard let page: Fresh<WorkoutSessionPage> = try? await reader.fetch(Endpoints.workoutSessions(query)) else { return [:] }
        var result: [String: SessionFocus] = [:]
        for session in page.value.sessions where session.exercises != nil {
            result[session.id] = SessionFocus(muscles: MuscleFocus.shares(session), isCardio: WorkoutTotals(session: session).isCardioOnly)
        }
        return result
    }
}

/// Totaux d'affichage d'une séance (séries faites, répétitions, tonnage). Ce ne sont que des sommes des
/// séries reçues ; records, XP et dépense restent ceux du serveur.
public struct WorkoutTotals: Equatable, Sendable {
    public var exercises: Int
    public var completedSets: Int
    public var reps: Int
    public var volumeKg: Double
    /// La partie cardio (course, vélo…), si la séance en a une.
    public var cardio: CardioTotals?
    /// La dépense de la séance, si elle est connue.
    public var calories: Double?

    /// Uniquement du cardio : ni séries ni répétitions à compter.
    public var isCardioOnly: Bool { cardio != nil && reps == 0 && volumeKg == 0 }

    public init(session: WorkoutSession) {
        let list = session.exercises ?? []
        let sets = list.flatMap { $0.sets ?? [] }.filter { $0.isCompleted && $0.setTypeValue != .warmup }
        exercises = list.filter { ($0.sets ?? []).contains(where: \.isCompleted) }.count
        completedSets = sets.count
        reps = sets.compactMap(\.reps).reduce(0, +)
        volumeKg = sets.reduce(0) { $0 + Double($1.reps ?? 0) * ($1.weightKg ?? 0) }
        cardio = CardioTotals(sets: sets)
        let burned = sets.compactMap(\.caloriesBurned).reduce(0, +)
        calories = [session.energy?.activeCalories, burned].compactMap { $0 }.first { $0 > 0 }
    }

    public init(state: LiveWorkoutState) {
        let done = state.exercises.flatMap(\.sets).filter { $0.completed && $0.setType != .warmup }
        exercises = state.exercises.filter { $0.completedSets > 0 }.count
        completedSets = done.count
        reps = done.compactMap(\.reps).reduce(0, +)
        volumeKg = done.reduce(0) { $0 + Double($1.reps ?? 0) * ($1.weightKg ?? 0) }
        cardio = CardioTotals(sets: done.map {
            WorkoutSet(id: $0.id, reps: $0.reps, durationSec: $0.durationSec, distanceKm: $0.distanceKm, avgHr: $0.avgHr)
        })
    }
}

/// Le cardio d'une séance : distance, temps, allure et cœur moyens.
public struct CardioTotals: Equatable, Sendable {
    public var distanceKm: Double
    public var durationSec: Double
    public var paceSecPerKm: Double?
    /// Moyenne pondérée par la durée de chaque série.
    public var avgHr: Double?

    /// Nil sans distance ni cœur : un gainage chronométré n'est pas du cardio.
    public init?(sets: [WorkoutSet]) {
        let list = sets.filter { ($0.reps ?? 0) == 0 && (($0.distanceKm ?? 0) > 0 || ($0.avgHr ?? 0) > 0) }
        guard !list.isEmpty else { return nil }
        distanceKm = list.compactMap(\.distanceKm).reduce(0, +)
        durationSec = list.compactMap(\.durationSec).reduce(0, +)
        // L'allure ne compte que les séries qui ont les deux.
        let paced = list.filter { ($0.distanceKm ?? 0) > 0 && ($0.durationSec ?? 0) > 0 }
        let distance = paced.compactMap(\.distanceKm).reduce(0, +)
        let time = paced.compactMap(\.durationSec).reduce(0, +)
        paceSecPerKm = distance > 0 ? time / distance : nil
        let beating = list.filter { ($0.avgHr ?? 0) > 0 }
        let weights = beating.reduce(0) { $0 + max($1.durationSec ?? 0, 1) }
        avgHr = beating.isEmpty ? nil : beating.reduce(0) { $0 + ($1.avgHr ?? 0) * max($1.durationSec ?? 0, 1) } / weights
    }
}

/// Une séance passée (lecture), avec suppression.
@MainActor
@Observable
public final class WorkoutSessionDetailModel {
    public private(set) var session: Loadable<WorkoutSession> = .idle
    public let sessionId: String
    private let context: FadioContext
    private let resolver: LocalIDResolving?

    public init(context: FadioContext, sessionId: String, resolver: LocalIDResolving? = nil) {
        self.context = context
        self.sessionId = sessionId
        self.resolver = resolver
    }

    public func load() async {
        guard let readable = await readableID() else {
            session = .failed(APIError(kind: .transport, detail: "pas encore envoyée"), previous: session.value)
            return
        }
        session.startLoading()
        let result: Loadable<WorkoutSessionEnvelope> = await context.reader.load(Endpoints.workoutSession(readable), previous: .idle)
        switch result {
        case .loaded(let envelope, let stale):
            session = envelope.session.map { .loaded($0, isStale: stale) } ?? .failed(APIError(kind: .notFound, status: 404), previous: nil)
        case .failed(let error, _):
            session = .failed(error, previous: session.value)
        default:
            break
        }
    }

    public var totals: WorkoutTotals? { session.value.map(WorkoutTotals.init(session:)) }

    public func delete() async throws {
        try await context.writer.enqueue(Endpoints.deleteWorkoutSession(sessionId), label: session.value?.name)
    }

    private func readableID() async -> String? {
        if let resolver { return await resolver.readableID(sessionId) }
        return LocalID(rawValue: sessionId) == nil ? sessionId : nil
    }
}

/// Progression d'un exercice : points par séance et records.
@MainActor
@Observable
public final class ExerciseProgressModel {
    public private(set) var progression: Loadable<ExerciseProgression> = .idle
    public private(set) var records: [PersonalRecord] = []
    public let exerciseId: String

    private let context: FadioContext

    public init(context: FadioContext, exerciseId: String) {
        self.context = context
        self.exerciseId = exerciseId
    }

    public func load() async {
        progression.startLoading()
        progression = await context.reader.load(Endpoints.exerciseProgression(exerciseId, limit: 50), previous: progression)
        if let list: Fresh<PersonalRecordList> = try? await context.reader.fetch(Endpoints.personalRecords(exerciseId: exerciseId, limit: 20)) {
            records = list.value.records
        }
    }

    /// Points datés, du plus ancien au plus récent, pour le graphique.
    public var chartPoints: [ProgressionPoint] {
        (progression.value?.points ?? []).filter { $0.day != nil }.sorted { $0.day! < $1.day! }
    }
}

/// Le bilan de fin de séance : la séance du serveur (dès qu'elle est envoyée) et ses records.
@MainActor
@Observable
public final class WorkoutSummaryModel {
    public private(set) var session: WorkoutSession?
    public private(set) var records: [PersonalRecord] = []
    public private(set) var isLoading = false
    /// Vrai tant que la séance n'est pas encore sur le serveur (hors ligne).
    public private(set) var isWaitingForSync = false
    public let sessionId: String
    /// Ce que l'iPhone sait déjà (séance faite sur cet iPhone).
    public let local: LiveWorkoutState?
    /// Ce qu'on vient d'enregistrer depuis l'écran de fin.
    public let completion: WorkoutCompletion?

    private let context: FadioContext
    private let resolver: LocalIDResolving?

    public init(context: FadioContext, sessionId: String, local: LiveWorkoutState?, completion: WorkoutCompletion? = nil,
                resolver: LocalIDResolving? = nil) {
        self.context = context
        self.completion = completion
        self.sessionId = sessionId
        self.local = local
        self.resolver = resolver
    }

    public func load() async {
        let readable: String?
        if let resolver { readable = await resolver.readableID(sessionId) } else { readable = LocalID(rawValue: sessionId) == nil ? sessionId : nil }
        guard let readable else {
            isWaitingForSync = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        if let fresh: Fresh<WorkoutSessionEnvelope> = try? await context.reader.fetch(Endpoints.workoutSession(readable)) {
            // La fin attend encore dans la file d'envoi : le serveur montrerait une séance sans ses séries.
            let isStale = local != nil && ["planned", "in_progress"].contains(fresh.value.session?.status ?? "")
            if !isStale { session = fresh.value.session }
            isWaitingForSync = isStale
        }
        if let list: Fresh<PersonalRecordList> = try? await context.reader.fetch(Endpoints.personalRecords(limit: 50)) {
            records = list.value.records.filter { $0.sessionId == readable }
        }
    }

    public var name: String? { completion?.name ?? session?.name ?? local?.name }

    /// Les calories : celles qu'on vient d'enregistrer, sinon celles du serveur.
    public var calories: Double? { completion?.energy?.activeCalories ?? totals?.calories }

    /// Les muscles travaillés.
    public var muscles: [MuscleShare] {
        if let local { return MuscleFocus.shares(local) }
        return session.map(MuscleFocus.shares) ?? []
    }

    public var totals: WorkoutTotals? {
        if let session, session.exercises != nil { return WorkoutTotals(session: session) }
        return local.map(WorkoutTotals.init(state:))
    }

    /// Durée : celle du serveur, sinon celle mesurée sur l'iPhone.
    public func duration(now: Date) -> TimeInterval? {
        if let completion { return completion.durationSec }
        if let seconds = session?.draftState?["manualDurationSec"]?.numberValue ?? session?.durationSec { return seconds }
        if let started = WorkoutDates.parse(session?.startedAt), let finished = WorkoutDates.parse(session?.finishedAt ?? session?.completedAt) {
            return finished.timeIntervalSince(started)
        }
        return local?.elapsed(at: now)
    }
}
