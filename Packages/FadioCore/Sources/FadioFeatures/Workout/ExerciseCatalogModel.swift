import Foundation
import Observation

/// Où garder le catalogue d'exercices (avec son ETag) entre deux lancements.
public protocol ExerciseCatalogPersisting: Sendable {
    func load() -> ExerciseCatalogStore?
    func save(_ store: ExerciseCatalogStore)
}

public final class FileExerciseCatalogPersistence: ExerciseCatalogPersisting, @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    public func load() -> ExerciseCatalogStore? {
        lock.withLock {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(ExerciseCatalogStore.self, from: data)
        }
    }

    public func save(_ store: ExerciseCatalogStore) {
        lock.withLock {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(store) { try? data.write(to: url, options: .atomic) }
        }
    }
}

public final class MemoryExerciseCatalogPersistence: ExerciseCatalogPersisting, @unchecked Sendable {
    private let lock = NSLock()
    private var store: ExerciseCatalogStore?

    public init(_ store: ExerciseCatalogStore? = nil) {
        self.store = store
    }

    public func load() -> ExerciseCatalogStore? { lock.withLock { store } }
    public func save(_ store: ExerciseCatalogStore) { lock.withLock { self.store = store } }
}

/// Le catalogue d'exercices : gardé sur l'iPhone, revalidé avec `If-None-Match`, filtré localement.
@MainActor
@Observable
public final class ExerciseCatalogModel {
    public private(set) var all: [Exercise] = [] {
        didSet { searchEntries = [:] }
    }
    public private(set) var isLoading = false
    public private(set) var error: APIError?
    /// Vrai si l'on montre le catalogue gardé faute de réseau.
    public private(set) var isStale = false

    public var searchText = ""
    public var category: ExerciseCategory?
    public var muscle: String?
    public var equipment: String?
    public var onlyCustom = false

    /// Le type de saisie choisi pour un exercice (identifiant du catalogue : `reps`, `duration`, `distance`, `mixed`).
    public private(set) var unitChoices: [String: String] = [:]

    /// Ce qui revient dans les séances terminées (liste « Mes exercices »).
    public private(set) var usage = ExerciseUsage()
    /// L'ordre de « Mes exercices ».
    public var habitSort: ExerciseHabitSort = .recent
    /// Choisis depuis l'ouverture de l'app, le dernier d'abord : récents avant même la fin de la séance.
    private var picked: [String] = []
    @ObservationIgnored private var usageLoadedAt: Date?
    @ObservationIgnored private var isLoadingUsage = false

    /// Le plafond du serveur, comme la webapp. À 1 000, la fin de l'alphabet manquait : ni tractions ni exercices perso.
    nonisolated static let fullQuery = ExerciseQuery(limit: 2_000)

    private let context: FadioContext
    private let persistence: ExerciseCatalogPersisting
    private var store: ExerciseCatalogStore
    /// Exercices perso créés sur l'iPhone, pas encore revenus du serveur.
    private var pendingCustom: [Exercise] = []
    /// Choisis sur cet iPhone, peut-être pas encore arrivés au serveur : ils passent avant sa réponse.
    private var localChoices: [String: String] = [:]
    @ObservationIgnored private var searchEntries: [String: ExerciseSearch.Entry] = [:]

    public init(context: FadioContext, persistence: ExerciseCatalogPersisting) {
        self.context = context
        self.persistence = persistence
        let saved = persistence.load()
        let full = ExerciseCatalogStore(query: Self.fullQuery)
        // Un catalogue gardé avec l'ancienne limite reste affiché, mais se retélécharge en entier.
        store = saved.flatMap { $0.query == full.query ? $0 : nil } ?? full
        all = saved?.exercises ?? []
    }

    /// Rien de gardé, ou un catalogue incomplet.
    public var needsDownload: Bool { store.body == nil }

    /// Revalide le catalogue (un 304 garde ce qu'on a).
    public func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await context.reader.sendLive(store.request)
            try store.apply(response, at: context.now())
            persistence.save(store)
            all = store.exercises
            pendingCustom.removeAll { local in all.contains { $0.name == local.name && $0.isCustom == true } }
            error = nil
            isStale = false
        } catch let failure as APIError {
            isStale = !all.isEmpty
            error = all.isEmpty ? failure : nil
        } catch {
            // 304 sans cache, ou réponse illisible : on repart de zéro au prochain essai.
            store = ExerciseCatalogStore(query: Self.fullQuery)
            self.error = APIError(kind: .decoding, detail: String(describing: error))
        }
    }

    public var exercises: [Exercise] {
        let query = ExerciseSearch.Query(searchText)
        let result = (pendingCustom + all).filter { keep($0) }.map { withChoice($0) }
        if !query.isEmpty {
            // À égalité, ses exercices habituels passent devant, comme sur la webapp.
            return ExerciseSearch.rank(result, query: query, uses: { usage.counts[$0.id] ?? 0 }, prepared: { searchEntry($0) })
        }
        return result.sorted { lhs, rhs in
            let l = lhs.displayName ?? "", r = rhs.displayName ?? ""
            return l.localizedCaseInsensitiveCompare(r) == .orderedAscending
        }
    }

    /// Le catalogue en listes à faire défiler ; pendant une recherche, une seule liste de résultats.
    public var lists: [ExerciseList] {
        let found = exercises
        if !ExerciseSearch.Query(searchText).isEmpty {
            return found.isEmpty ? [] : [ExerciseList(kind: .results, exercises: found)]
        }
        return ExerciseList.browse(found, mine: usage.sorted(by: habitSort, picked: picked))
    }

    /// Un exercice vient d'être choisi : il rejoint « Mes exercices ».
    public func markPicked(_ exercise: Exercise) {
        picked.removeAll { $0 == exercise.id }
        picked.insert(exercise.id, at: 0)
    }

    /// Lit tout l'historique, mois par mois : d'abord ce que l'iPhone a gardé, puis le serveur (au plus toutes les cinq
    /// minutes). `force` : relit aussi les mois passés.
    public func loadUsage(force: Bool = false) async {
        guard !isLoadingUsage else { return }
        let now = context.now()
        if !force, let usageLoadedAt, now.timeIntervalSince(usageLoadedAt) < 300 { return }
        isLoadingUsage = true
        defer { isLoadingUsage = false }

        let months = ExerciseUsageMonth.all(today: context.today, startOfDay: context.startOfDay)
        if usage.recent.isEmpty, let kept = await Self.keptUsage(months, reader: context.reader) { usage = kept }

        var sessions: [[String]] = []
        var emptyMonths = 0
        var isStale = false
        for month in months {
            // Hors ligne, et rien de gardé pour ce mois : on reste sur ce qu'on montre.
            guard let read = await Self.read(month, reader: context.reader, now: now, force: force) else { return }
            isStale = isStale || read.isStale
            sessions += read.sessions
            emptyMonths = read.sessions.isEmpty ? emptyMonths + 1 : 0
            // Première ouverture : le mois en cours s'affiche sans attendre les autres.
            if usage.recent.isEmpty { usage = ExerciseUsage(sessions: sessions) }
            if emptyMonths >= ExerciseUsageMonth.emptyBeforeStopping { break }
        }
        usage = ExerciseUsage(sessions: sessions)
        if !isStale { usageLoadedAt = now }
    }

    /// Hors du fil principal : un mois de séances complètes est long à décoder.
    private nonisolated static func keptUsage(_ months: [ExerciseUsageMonth], reader: CachingReader) async -> ExerciseUsage? {
        var sessions: [[String]] = []
        for month in months {
            let kept: Fresh<ExerciseUsagePage>? = reader.cached(Endpoints.workoutSessions(month.query))
            sessions += kept?.value.exerciseIDs ?? []
        }
        return sessions.isEmpty ? nil : ExerciseUsage(sessions: sessions)
    }

    private nonisolated static func read(_ month: ExerciseUsageMonth, reader: CachingReader, now: Date,
                                         force: Bool) async -> (sessions: [[String]], isStale: Bool)? {
        let request = Endpoints.workoutSessions(month.query)
        if !force, let kept: Fresh<ExerciseUsagePage> = reader.cached(request), kept.fetchedAt >= month.settledAt,
           now.timeIntervalSince(kept.fetchedAt) < 30 * 86_400 {
            return (sessions: kept.value.exerciseIDs, isStale: false)
        }
        guard let page: Fresh<ExerciseUsagePage> = try? await reader.fetch(request) else { return nil }
        return (sessions: page.value.exerciseIDs, isStale: page.isStale)
    }

    private func searchEntry(_ exercise: Exercise) -> ExerciseSearch.Entry {
        if let known = searchEntries[exercise.id] { return known }
        let entry = ExerciseSearch.Entry(exercise)
        searchEntries[exercise.id] = entry
        return entry
    }

    private func withChoice(_ exercise: Exercise) -> Exercise {
        guard let choice = unitChoices[exercise.id] else { return exercise }
        var result = exercise
        result.unitChoice = choice
        return result
    }

    private func keep(_ exercise: Exercise) -> Bool {
        if exercise.isArchived { return false }
        if onlyCustom && exercise.isCustom != true { return false }
        if let category, exercise.categoryValue != category { return false }
        if let muscle {
            let secondary: [String] = exercise.secondaryMuscles ?? []
            if exercise.primaryMuscle != muscle && !secondary.contains(muscle) { return false }
        }
        if let equipment, exercise.equipment != equipment { return false }
        return true
    }

    /// Les muscles et équipements présents, pour les filtres.
    public var muscles: [String] { Array(Set(all.compactMap(\.primaryMuscle).filter { !$0.isEmpty })).sorted() }
    public var equipments: [String] { Array(Set(all.compactMap(\.equipment).filter { !$0.isEmpty })).sorted() }

    public func exercise(id: String) -> Exercise? { (pendingCustom + all).first { $0.id == id }.map { withChoice($0) } }

    /// Les types de saisie choisis, ici ou sur la webapp (gardés pour le hors ligne).
    public func loadUnitChoices() async {
        guard let fresh: Fresh<ExercisePreferences> = try? await context.reader.fetch(Endpoints.exercisePreferences()) else { return }
        unitChoices = fresh.value.units.merging(localChoices) { _, local in local }
    }

    /// Choisit le type de saisie d'un exercice, une fois pour toutes.
    public func setUnitChoice(_ choice: ExerciseUnitChoice, exerciseId: String) async {
        unitChoices[exerciseId] = choice.rawValue
        localChoices[exerciseId] = choice.rawValue
        guard let request = try? Endpoints.setExerciseUnit(exerciseId, unit: choice) else { return }
        _ = try? await context.writer.enqueue(request, label: exercise(id: exerciseId)?.displayName)
    }

    /// Crée un exercice perso (hors ligne possible). Rend l'exercice provisoire, utilisable tout de suite.
    @discardableResult
    public func createCustom(name: String, category: ExerciseCategory?, primaryMuscle: String?, equipment: String?) async throws -> Exercise {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw APIError(kind: .validation, status: 400) }
        let local = LocalID()
        let input = ExerciseInput(name: trimmed, category: category, primaryMuscle: primaryMuscle, equipment: equipment)
        try await context.writer.enqueue(try Endpoints.createExercise(input), label: trimmed,
                                         produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.customExercise))
        let exercise = Exercise(id: local.rawValue, name: trimmed, category: category?.rawValue, primaryMuscle: primaryMuscle,
                                equipment: equipment, isCustom: true)
        pendingCustom.insert(exercise, at: 0)
        return exercise
    }

    public func archive(_ exercise: Exercise) async throws {
        try await context.writer.enqueue(Endpoints.archiveExercise(exercise.id), label: exercise.displayName)
        pendingCustom.removeAll { $0.id == exercise.id }
        all.removeAll { $0.id == exercise.id }
    }
}
