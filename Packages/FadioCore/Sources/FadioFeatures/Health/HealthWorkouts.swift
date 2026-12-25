import Foundation
import Observation

// Fadio → Apple Santé. Chaque séance terminée devient un entraînement dans Santé (horaires, durée, calories).
// La liste du serveur fait foi : une séance corrigée est réécrite, une séance supprimée est retirée, et une séance
// faite hors ligne part quand le serveur la connaît. Fadio ne relit jamais ces entraînements ni ces calories.
// HealthKit lui-même vit dans l'app (`Fadio/Settings/Health`) ; ici, la logique testable.

/// Une séance prête à écrire dans Santé.
public struct HealthWorkoutRecord: Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable, CaseIterable {
        case strength, running, walking, cycling, rowing, elliptical, swimming, mobility, mixedCardio, other
    }

    public var sessionId: String
    public var name: String?
    public var day: DayKey
    public var start: Date
    public var end: Date
    public var activeCalories: Double?
    public var kind: Kind

    /// Au-delà d'une journée, ce n'est plus une séance mais une erreur d'horaire.
    public static let maximumDuration: TimeInterval = 24 * 3600

    /// Nil si la séance n'est pas terminée, n'a ni début ni durée, ou finirait dans le futur.
    public init?(session: WorkoutSession, now: Date) {
        guard session.statusValue == .completed, let day = session.entryDay,
              let start = WorkoutDates.parse(session.startedAt) else { return nil }
        let measured = session.durationSec ?? 0
        let duration = measured > 0 ? measured
            : (WorkoutDates.parse(session.finishedAt ?? session.completedAt)?.timeIntervalSince(start) ?? 0)
        guard duration >= 1, duration <= Self.maximumDuration else { return nil }
        let end = start.addingTimeInterval(duration.rounded())
        guard end <= now.addingTimeInterval(60) else { return nil }
        sessionId = session.id
        name = session.name.flatMap { $0.isEmpty ? nil : $0 }
        self.day = day
        self.start = start
        self.end = end
        activeCalories = WorkoutTotals(session: session).calories
        kind = Self.kind(session)
    }

    /// Ce qui, changé, demande de réécrire la séance. Le genre n'y est pas : la liste légère ne le connaît pas.
    public var digest: String {
        let calories = activeCalories.map { String(Int($0.rounded())) } ?? "-"
        return "\(Int(start.timeIntervalSince1970))|\(Int(end.timeIntervalSince1970))|\(calories)|\(name ?? "")"
    }

    /// Dès qu'il y a de la musculation, c'est une séance de musculation ; sinon, le cardio fait.
    static func kind(_ session: WorkoutSession) -> Kind {
        let kinds = (session.exercises ?? [])
            .filter { ($0.sets ?? []).contains(where: \.isCompleted) }
            .map(kind(of:))
        if kinds.isEmpty || kinds.contains(.strength) { return .strength }
        let cardio = Set(kinds.filter { $0 != .mobility })
        if cardio.isEmpty { return .mobility }
        return cardio.count == 1 ? cardio.first ?? .other : .mixedCardio
    }

    static func kind(of item: SessionExercise) -> Kind {
        let sets = (item.sets ?? []).filter(\.isCompleted)
        let text = [item.name, item.exercise?.name, item.exercise?.nameEn, item.exercise?.key].compactMap { $0 }.joined(separator: " ")
            .replacingOccurrences(of: "_", with: " ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

        switch item.exercise?.category?.lowercased() {
        case "strength": return .strength
        case "mobility": return .mobility
        case "sport": return has("natation|swim") ? .swimming : .other
        case "cardio": break
        default:
            // Sans fiche : une distance ne se trouve que dans du cardio.
            guard sets.contains(where: { ($0.distanceKm ?? 0) > 0 }) else { return .strength }
        }
        if has("natation|swim") { return .swimming }
        if has("elliptical|elliptique") { return .elliptical }
        if has("rowing|rameur|aviron") { return .rowing }
        if has("cycling|velo|bike|spinning") { return .cycling }
        if has("walking|marche|hiking|randonnee") { return .walking }
        if has("treadmill|tapis") {
            // Un « tapis de course » sert aux deux : l'allure décide.
            let distance = sets.compactMap(\.distanceKm).reduce(0, +)
            let hours = sets.compactMap(\.durationSec).reduce(0, +) / 3600
            return hours > 0 && distance > 0 && distance / hours < 7 ? .walking : .running
        }
        if has("running|course|jogging") { return .running }
        return .mixedCardio
    }
}

/// Ce qu'il reste à proposer pour relier Santé ; nil s'il n'y a rien à demander.
public struct HealthOffer: Equatable, Sendable {
    /// Lire les pas et le poids.
    public var asksMeasures: Bool
    /// Ajouter les séances.
    public var asksWorkouts: Bool

    public init?(isAvailable: Bool, wasOffered: Bool, importsMeasures: Bool, exportsWorkouts: Bool) {
        guard isAvailable, !wasOffered, !(importsMeasures && exportsWorkouts) else { return nil }
        asksMeasures = !importsMeasures
        asksWorkouts = !exportsWorkouts
    }
}

/// Ce que Santé sait écrire pour Fadio (HealthKit dans l'app, un faux dans les tests).
public protocol HealthWorkoutWriting: Sendable {
    var isAvailable: Bool { get }
    /// L'utilisateur a accepté l'écriture des séances (Santé le dit pour l'écriture, pas pour la lecture).
    var canWrite: Bool { get }
    func requestAuthorization() async throws
    /// Écrit la séance ; remplace celle que Fadio avait déjà écrite pour le même identifiant.
    func save(_ record: HealthWorkoutRecord) async throws
    /// Retire ce que Fadio avait écrit pour cette séance (sans erreur s'il n'y a rien).
    func remove(sessionId: String) async throws
}

/// Ce que l'iPhone a écrit dans Santé, par compte.
public struct HealthWorkoutsMemory: Codable, Equatable, Sendable {
    public struct Written: Codable, Equatable, Sendable {
        public var day: DayKey
        /// Vide pendant une écriture : interrompue, elle sera refaite.
        public var digest: String
    }

    public var enabled = false
    /// Seules les séances à partir de ce jour partent : le passé peut déjà être dans Santé par une autre app.
    public var since: DayKey?
    public var written: [String: Written] = [:]

    public init() {}
}

public protocol HealthWorkoutsMemoryStore: Sendable {
    func load(userID: String) -> HealthWorkoutsMemory
    func save(_ memory: HealthWorkoutsMemory, userID: String)
}

public final class UserDefaultsHealthWorkoutsStore: HealthWorkoutsMemoryStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// L'identifiant du compte est dans la clé : effacer le compte efface aussi cette mémoire.
    private func key(_ userID: String) -> String { "healthWorkouts-\(userID)" }

    public func load(userID: String) -> HealthWorkoutsMemory {
        guard let data = defaults.data(forKey: key(userID)),
              let memory = try? JSONDecoder().decode(HealthWorkoutsMemory.self, from: data) else { return HealthWorkoutsMemory() }
        return memory
    }

    public func save(_ memory: HealthWorkoutsMemory, userID: String) {
        if let data = try? JSONEncoder().encode(memory) { defaults.set(data, forKey: key(userID)) }
    }
}

/// « Ajouter mes séances à Santé » : activé par l'utilisateur, puis tenu à jour tout seul.
@MainActor
@Observable
public final class HealthWorkoutsController {
    public enum State: Equatable, Sendable {
        case idle
        case syncing
        /// Terminé : nombre de séances écrites ou réécrites.
        case done(written: Int)
        case failed(APIError)
        /// L'écriture a été refusée dans Santé.
        case denied
    }

    public private(set) var state: State = .idle
    public private(set) var memory = HealthWorkoutsMemory()
    public private(set) var userID: String?
    private var needsAnotherPass = false
    private let writer: any HealthWorkoutWriting
    private let store: any HealthWorkoutsMemoryStore
    private let now: @Sendable () -> Date

    /// Une séance corrigée ou supprimée plus d'un mois après reste telle quelle dans Santé.
    public static let days = 30

    public init(writer: any HealthWorkoutWriting, store: any HealthWorkoutsMemoryStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.writer = writer
        self.store = store
        self.now = now
    }

    public var isAvailable: Bool { writer.isAvailable }
    public var isEnabled: Bool { memory.enabled }

    /// Le compte connecté (nil : déconnecté, plus rien ne s'écrit).
    public func configure(userID: String?) {
        guard userID != self.userID else { return }
        self.userID = userID
        memory = userID.map(store.load(userID:)) ?? HealthWorkoutsMemory()
        state = .idle
    }

    /// Active : demande l'accès (seulement maintenant), puis écrit les séances du jour.
    public func enable(today: DayKey, using reader: CachingReader) async {
        guard let userID, writer.isAvailable else { return }
        do {
            try await writer.requestAuthorization()
        } catch {
            state = .denied
            return
        }
        guard self.userID == userID else { return }
        guard writer.canWrite else {
            state = .denied
            return
        }
        memory.enabled = true
        memory.since = today
        store.save(memory, userID: userID)
        await sync(today: today, using: reader)
    }

    /// Désactive. Ce qui est déjà dans Santé y reste ; on s'en souvient pour ne pas l'écrire deux fois.
    public func disable() {
        guard let userID else { return }
        memory.enabled = false
        store.save(memory, userID: userID)
        state = .idle
    }

    /// Compare les séances du serveur à ce qui est écrit, et ne touche qu'aux différences.
    public func sync(today: DayKey, using reader: CachingReader) async {
        guard let userID, memory.enabled, writer.isAvailable else { return }
        guard state != .syncing else {
            needsAnotherPass = true
            return
        }
        guard writer.canWrite else {
            state = .denied
            return
        }
        state = .syncing
        var written = 0
        do {
            repeat {
                needsAnotherPass = false
                written += try await pass(userID: userID, today: today, reader: reader)
            } while needsAnotherPass && isWanted(userID)
            if self.userID == userID { state = memory.enabled ? .done(written: written) : .idle }
        } catch {
            guard self.userID == userID else { return }
            state = .failed((error as? APIError) ?? APIError(kind: .transport, detail: String(describing: error)))
        }
    }

    private func isWanted(_ userID: String) -> Bool { self.userID == userID && memory.enabled }

    private func pass(userID: String, today: DayKey, reader: CachingReader) async throws -> Int {
        let from = max(memory.since ?? today, today.adding(days: -(Self.days - 1)))
        // Demain compris : une séance peut être datée dans un fuseau en avance.
        let to = today.adding(days: 1)
        guard from <= to else { return 0 }
        let query = WorkoutSessionQuery(view: .summary, status: .completed, from: from, to: to, limit: WorkoutSessionQuery.maximumLimit)
        let page: WorkoutSessionPage = try await reader.fetchLive(Endpoints.workoutSessions(query))
        guard isWanted(userID) else { return 0 }

        let records = page.sessions.compactMap { HealthWorkoutRecord(session: $0, now: now()) }
        let changed = records.filter { memory.written[$0.sessionId]?.digest != $0.digest }.sorted { $0.start < $1.start }
        let known = try await readKinds(of: changed, reader: reader)
        var count = 0
        // Une séance que Santé refuse n'empêche pas les autres de partir.
        var firstError: Error?
        for var record in changed {
            guard isWanted(userID) else { return count }
            let digest = record.digest
            record.kind = known[record.sessionId] ?? record.kind
            // Noté avant d'écrire : une écriture interrompue sera refaite, jamais oubliée.
            remember(record.sessionId, .init(day: record.day, digest: ""), userID: userID)
            do {
                try await writer.save(record)
            } catch {
                firstError = firstError ?? error
                continue
            }
            guard self.userID == userID else { return count }
            remember(record.sessionId, .init(day: record.day, digest: digest), userID: userID)
            count += 1
        }

        // Une liste coupée ne prouve pas qu'une séance a disparu.
        if !page.hasMore {
            let listed = Set(page.sessions.map(\.id))
            for (id, item) in memory.written where item.day >= from && item.day <= to && !listed.contains(id) {
                guard isWanted(userID) else { return count }
                do {
                    try await writer.remove(sessionId: id)
                } catch {
                    firstError = firstError ?? error
                    continue
                }
                guard self.userID == userID else { return count }
                remember(id, nil, userID: userID)
            }
        }
        let oldest = today.adding(days: -Self.days * 2)
        memory.written = memory.written.filter { $0.value.day >= oldest }
        store.save(memory, userID: userID)
        if let firstError { throw firstError }
        return count
    }

    /// La liste légère n'a pas les exercices : on relit en entier les seuls jours qui ont changé.
    private func readKinds(of records: [HealthWorkoutRecord], reader: CachingReader) async throws -> [String: HealthWorkoutRecord.Kind] {
        guard let from = records.map(\.day).min(), let to = records.map(\.day).max() else { return [:] }
        let query = WorkoutSessionQuery(view: .full, status: .completed, from: from, to: to, limit: WorkoutSessionQuery.maximumLimit)
        let page: WorkoutSessionPage = try await reader.fetchLive(Endpoints.workoutSessions(query))
        return Dictionary(page.sessions.map { ($0.id, HealthWorkoutRecord.kind($0)) }, uniquingKeysWith: { first, _ in first })
    }

    private func remember(_ id: String, _ item: HealthWorkoutsMemory.Written?, userID: String) {
        memory.written[id] = item
        store.save(memory, userID: userID)
    }
}
