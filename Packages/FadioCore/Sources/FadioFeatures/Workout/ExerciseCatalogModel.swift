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
    public private(set) var all: [Exercise] = []
    public private(set) var isLoading = false
    public private(set) var error: APIError?
    /// Vrai si l'on montre le catalogue gardé faute de réseau.
    public private(set) var isStale = false

    public var searchText = ""
    public var category: ExerciseCategory?
    public var muscle: String?
    public var equipment: String?
    public var onlyCustom = false

    private let context: FadioContext
    private let persistence: ExerciseCatalogPersisting
    private var store: ExerciseCatalogStore
    /// Exercices perso créés sur l'iPhone, pas encore revenus du serveur.
    private var pendingCustom: [Exercise] = []

    public init(context: FadioContext, persistence: ExerciseCatalogPersisting) {
        self.context = context
        self.persistence = persistence
        store = persistence.load() ?? ExerciseCatalogStore(query: ExerciseQuery(limit: 1000))
        all = store.exercises
    }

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
            store = ExerciseCatalogStore(query: ExerciseQuery(limit: 1000))
            self.error = APIError(kind: .decoding, detail: String(describing: error))
        }
    }

    public var exercises: [Exercise] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = (pendingCustom + all).filter { keep($0, text: text) }
        return result.sorted { lhs, rhs in
            let l = lhs.displayName ?? "", r = rhs.displayName ?? ""
            return l.localizedCaseInsensitiveCompare(r) == .orderedAscending
        }
    }

    private func keep(_ exercise: Exercise, text: String) -> Bool {
        if exercise.isArchived { return false }
        if onlyCustom && exercise.isCustom != true { return false }
        if let category, exercise.categoryValue != category { return false }
        if let muscle {
            let secondary: [String] = exercise.secondaryMuscles ?? []
            if exercise.primaryMuscle != muscle && !secondary.contains(muscle) { return false }
        }
        if let equipment, exercise.equipment != equipment { return false }
        return text.isEmpty || Self.matches(exercise, text)
    }

    /// Les muscles et équipements présents, pour les filtres.
    public var muscles: [String] { Array(Set(all.compactMap(\.primaryMuscle).filter { !$0.isEmpty })).sorted() }
    public var equipments: [String] { Array(Set(all.compactMap(\.equipment).filter { !$0.isEmpty })).sorted() }

    public func exercise(id: String) -> Exercise? { (pendingCustom + all).first { $0.id == id } }

    /// Recherche insensible aux accents et à la casse, sur le nom, l'étiquette et la clé.
    static func matches(_ exercise: Exercise, _ text: String) -> Bool {
        let needle = fold(text)
        return [exercise.displayName, exercise.name, exercise.key].compactMap { $0 }.contains { fold($0).contains(needle) }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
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
