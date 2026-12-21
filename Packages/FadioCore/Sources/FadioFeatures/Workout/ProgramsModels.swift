import Foundation
import Observation

/// La liste des programmes.
@MainActor
@Observable
public final class ProgramsModel {
    public private(set) var routines: Loadable<[Routine]> = .idle
    /// Programmes créés sur l'iPhone, pas encore relus du serveur.
    public private(set) var pending: [Routine] = []

    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        routines.startLoading()
        let result: Loadable<RoutineList> = await context.reader.load(Endpoints.routines(), previous: routines.map { RoutineList(routines: $0) })
        routines = result.map(\.routines)
        if let loaded = routines.value {
            pending.removeAll { local in loaded.contains { $0.name == local.name } }
        }
    }

    public var visible: [Routine] {
        (pending + (routines.value ?? [])).filter { !$0.isArchived }
    }

    /// Crée un programme vide. Rend son identifiant (local tant qu'il n'est pas envoyé).
    @discardableResult
    public func create(name: String) async throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw APIError(kind: .validation, status: 400) }
        let local = LocalID()
        try await context.writer.enqueue(try Endpoints.createRoutine(RoutineInput(name: trimmed)), label: trimmed,
                                         produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.routine))
        pending.insert(Routine(id: local.rawValue, name: trimmed, days: []), at: 0)
        return local.rawValue
    }

    public func delete(_ routine: Routine) async throws {
        try await context.writer.enqueue(Endpoints.deleteRoutine(routine.id), label: routine.name)
        pending.removeAll { $0.id == routine.id }
        if case .loaded(let list, let stale) = routines {
            routines = .loaded(list.filter { $0.id != routine.id }, isStale: stale)
        }
    }
}

/// Un programme, modifié sur place : chaque geste part dans la file et s'affiche aussitôt.
@MainActor
@Observable
public final class RoutineEditorModel {
    public private(set) var routine: Loadable<Routine> = .idle
    public let routineId: String

    private let context: FadioContext
    private let resolver: LocalIDResolving?

    public init(context: FadioContext, routineId: String, resolver: LocalIDResolving? = nil, initial: Routine? = nil) {
        self.context = context
        self.routineId = routineId
        self.resolver = resolver
        if let initial { routine = .loaded(initial, isStale: false) }
    }

    public func load() async {
        // Un programme créé hors ligne n'a rien à lire tant qu'il n'est pas envoyé.
        let readable = await resolver?.readableID(routineId) ?? (LocalID(rawValue: routineId) == nil ? routineId : nil)
        guard let readable else {
            if routine.value == nil { routine = .loaded(Routine(id: routineId, days: []), isStale: true) }
            return
        }
        let previous = routine
        routine.startLoading()
        let result: Loadable<RoutineEnvelope> = await context.reader.load(Endpoints.routine(readable), previous: .idle)
        switch result {
        case .loaded(let envelope, let stale):
            if let value = envelope.routine {
                // Garde l'identifiant demandé (local ou serveur) pour les gestes suivants.
                routine = .loaded(Routine(id: routineId, name: value.name, description: value.description,
                                          archived: value.archived, days: value.days), isStale: stale)
            } else {
                routine = .failed(APIError(kind: .notFound, status: 404), previous: previous.value)
            }
        case .failed(let error, _):
            routine = .failed(error, previous: previous.value)
        case .idle, .loading:
            routine = previous
        }
    }

    public var days: [RoutineDay] { routine.value?.sortedDays ?? [] }

    public func rename(_ name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try await context.writer.enqueue(try Endpoints.updateRoutine(routineId, RoutineInput(name: trimmed)), label: trimmed)
        mutate { $0.name = trimmed }
    }

    @discardableResult
    public func addDay(name: String) async throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = LocalID()
        let occupied = Set(days.compactMap(\.dayIndex))
        guard let index = (0...30).first(where: { !occupied.contains($0) }) else { throw APIError(kind: .validation) }
        try await context.writer.enqueue(try Endpoints.addRoutineDay(routineId: routineId, RoutineDayInput(name: trimmed.isEmpty ? nil : trimmed, dayIndex: index)),
                                         label: trimmed, produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.routineDay))
        mutate { $0.days = ($0.days ?? []) + [RoutineDay(id: local.rawValue, routineId: routineId, name: trimmed, dayIndex: index, exercises: [])] }
        return local.rawValue
    }

    public func renameDay(_ dayId: String, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try await context.writer.enqueue(try Endpoints.updateRoutineDay(dayId, RoutineDayInput(name: trimmed)), label: trimmed)
        mutateDay(dayId) { $0.name = trimmed }
    }

    public func deleteDay(_ dayId: String) async throws {
        try await context.writer.enqueue(Endpoints.deleteRoutineDay(dayId), label: nil)
        mutate { $0.days?.removeAll { $0.id == dayId } }
    }

    /// Ajoute un exercice à un jour avec sa cible (« 3 × 8–12 », repos).
    public func addExercise(_ exercise: Exercise, to dayId: String, sets: Int = 3, repMin: Int? = 8, repMax: Int? = 12, restSec: Double? = nil) async throws {
        let local = LocalID()
        let order = days.first { $0.id == dayId }?.exercises?.count ?? 0
        let input = RoutineExerciseInput(exerciseId: exercise.id, orderIndex: order, targetSets: sets, repRangeMin: repMin,
                                         repRangeMax: repMax, restSecDefault: restSec)
        try await context.writer.enqueue(try Endpoints.addRoutineExercise(dayId: dayId, input), label: exercise.displayName,
                                         produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.routineExercise))
        var item = RoutineExercise(id: local.rawValue, exerciseId: exercise.id, name: exercise.displayName, orderIndex: order,
                                   targetSets: sets, repRangeMin: repMin, repRangeMax: repMax, restSecDefault: restSec)
        item.exercise = exercise
        mutateDay(dayId) { $0.exercises = ($0.exercises ?? []) + [item] }
    }

    public func updateTarget(_ item: RoutineExercise, in dayId: String, sets: Int?, repMin: Int?, repMax: Int?, restSec: Double?) async throws {
        let input = RoutineExerciseInput(targetSets: sets, repRangeMin: repMin, repRangeMax: repMax, restSecDefault: restSec)
        try await context.writer.enqueue(try Endpoints.updateRoutineExercise(item.id, input), label: item.displayName)
        mutateDay(dayId) { day in
            guard let i = day.exercises?.firstIndex(where: { $0.id == item.id }) else { return }
            day.exercises?[i].targetSets = sets
            day.exercises?[i].repRangeMin = repMin
            day.exercises?[i].repRangeMax = repMax
            day.exercises?[i].restSecDefault = restSec
        }
    }

    public func removeExercise(_ item: RoutineExercise, from dayId: String) async throws {
        try await context.writer.enqueue(Endpoints.deleteRoutineExercise(item.id), label: item.displayName)
        mutateDay(dayId) { $0.exercises?.removeAll { $0.id == item.id } }
    }

    private func mutate(_ change: (inout Routine) -> Void) {
        guard var value = routine.value else { return }
        change(&value)
        routine = .loaded(value, isStale: routine.isStale)
    }

    private func mutateDay(_ dayId: String, _ change: (inout RoutineDay) -> Void) {
        mutate { routine in
            guard let i = routine.days?.firstIndex(where: { $0.id == dayId }) else { return }
            change(&routine.days![i])
        }
    }
}

/// Planifier un programme sur des semaines.
@MainActor
@Observable
public final class ScheduleModel {
    public var routineId: String?
    public var startDate: DayKey
    /// Jours choisis, 1 = lundi … 7 = dimanche. Le serveur attend 0 pour dimanche.
    public var weekdays: Set<Int> = [1, 3, 5]
    public var weeks: Int = 4
    public private(set) var isSaved = false

    private let context: FadioContext

    public init(context: FadioContext, routineId: String?) {
        self.context = context
        self.routineId = routineId
        startDate = context.today
    }

    public var canSave: Bool { routineId != nil && !weekdays.isEmpty && (1...26).contains(weeks) }

    /// Nombre de séances que la planification va créer.
    public var sessionCount: Int { weekdays.count * weeks }

    public func toggle(_ weekday: Int) {
        if weekdays.contains(weekday) { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
    }

    public func save(label: String?) async throws {
        guard let routineId, canSave else { throw APIError(kind: .validation, status: 400) }
        let input = RoutineScheduleInput(routineId: routineId, startDate: startDate, weekdays: weekdays.map { $0 == 7 ? 0 : $0 }.sorted(), weeks: weeks)
        try await context.writer.enqueue(try Endpoints.scheduleRoutine(input), label: label)
        isSaved = true
    }
}
