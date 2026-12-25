import Foundation
import Observation

/// Ce qu'on a décidé avant de commencer : l'ordre, les exercices retirés ou remplacés, l'échauffement et les charges.
/// Le moteur l'applique au moment où il crée (ou reprend) la séance.
public struct WorkoutPreparation: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        /// La place de l'exercice dans la séance d'origine, et l'exercice qui s'y trouvait.
        public var sourceIndex: Int
        public var sourceExerciseId: String
        /// L'exercice choisi à la place ; nil : le même.
        public var replacement: LiveExercise?
        public var previous: LivePrevious?
        public var weightKg: Double?
        public var reps: Int?
        public var warmup: [WarmupStep]

        public init(sourceIndex: Int, sourceExerciseId: String, replacement: LiveExercise? = nil, previous: LivePrevious? = nil,
                    weightKg: Double? = nil, reps: Int? = nil, warmup: [WarmupStep] = []) {
            self.sourceIndex = sourceIndex
            self.sourceExerciseId = sourceExerciseId
            self.replacement = replacement
            self.previous = previous
            self.weightKg = weightKg
            self.reps = reps
            self.warmup = warmup
        }
    }

    public struct Result: Equatable, Sendable {
        public var exercises: [LiveExercise]
        public var removed: [String]
        public var added: Set<String>

        public init(exercises: [LiveExercise], removed: [String] = [], added: Set<String> = []) {
            self.exercises = exercises
            self.removed = removed
            self.added = added
        }
    }

    public var items: [Item]

    public init(items: [Item]) {
        self.items = items
    }

    /// Applique les choix. Si la séance a changé depuis l'aperçu (modifiée sur un autre appareil), on garde la sienne.
    public func applied(to exercises: [LiveExercise]) -> Result {
        let isSame = items.allSatisfy { exercises.indices.contains($0.sourceIndex) && exercises[$0.sourceIndex].exerciseId == $0.sourceExerciseId }
        guard isSame, !items.isEmpty else { return Result(exercises: exercises) }
        var kept: [LiveExercise] = []
        var added: Set<String> = []
        for item in items {
            var exercise = exercises[item.sourceIndex]
            // Un exercice déjà commencé ne se remplace pas ici.
            if let replacement = item.replacement, exercise.completedSets == 0 {
                exercise = replacement
                exercise.id = LocalID().rawValue
                added.insert(exercise.id)
            }
            if let previous = item.previous { exercise.previous = previous }
            for index in exercise.sets.indices where !exercise.sets[index].completed && !exercise.sets[index].isPersisted && exercise.kind == .strength {
                if let weight = item.weightKg { exercise.sets[index].weightKg = weight }
                if let reps = item.reps { exercise.sets[index].reps = reps }
            }
            let warmup = item.warmup.map { LiveSet(weightKg: $0.weightKg, reps: $0.reps, setType: .warmup) }
            exercise.sets.insert(contentsOf: warmup, at: exercise.firstIncompleteIndex ?? 0)
            kept.append(exercise)
        }
        let ids = Set(kept.map(\.id))
        return Result(exercises: kept, removed: exercises.map(\.id).filter { !ids.contains($0) }, added: added)
    }
}

/// « Avant de commencer » : la séance prévue, ce qui change depuis la dernière fois, et de quoi l'ajuster au calme.
@MainActor
@Observable
public final class WorkoutPreviewModel {
    public enum Phase: Equatable { case loading, ready, unavailable }

    public private(set) var phase: Phase = .loading
    public private(set) var name: String?
    public private(set) var exercises: [LiveExercise] = []
    /// Les charges proposées, par exercice de la liste.
    public private(set) var suggestions: [String: LoadSuggestion] = [:]
    /// Les charges qui bloquent, avec leur conseil. Une séance plus légère n'est jamais appliquée d'office.
    public private(set) var stalls: [String: LoadTrend] = [:]
    public var addsWarmup = false

    private let context: FadioContext
    private let start: WorkoutStart
    private let catalogLookup: ((String) -> Exercise?)?
    /// L'exercice d'origine de chaque ligne.
    private var sources: [String: (index: Int, exerciseId: String)] = [:]
    private var replaced: Set<String> = []
    private var trends: [String: LoadTrend]?

    public init(context: FadioContext, start: WorkoutStart, catalogLookup: ((String) -> Exercise?)? = nil) {
        self.context = context
        self.start = start
        self.catalogLookup = catalogLookup
    }

    /// Seule une séance prévue ou un jour de programme se prépare : une séance libre est vide, une séance reprise est déjà lancée.
    public static func applies(to start: WorkoutStart) -> Bool {
        switch start {
        case .planned, .routineDay: return true
        case .empty, .resume: return false
        }
    }

    public func load() async {
        guard phase == .loading else { return }
        switch start {
        case .planned(let id):
            guard let fresh: Fresh<WorkoutSessionEnvelope> = try? await context.reader.fetch(Endpoints.workoutSession(id)),
                  let session = fresh.value.session else { return phase = .unavailable }
            show(LiveWorkoutModel.exercises(of: session, lookup: catalogLookup), name: session.name)
        case .routineDay(let routineId, let dayId, let dayName):
            guard let fresh: Fresh<RoutineEnvelope> = try? await context.reader.fetch(Endpoints.routine(routineId)),
                  let day = fresh.value.routine?.days?.first(where: { $0.id == dayId }) else { return phase = .unavailable }
            show(LiveWorkoutModel.exercises(of: day, lookup: catalogLookup), name: day.name ?? dayName)
        case .empty, .resume:
            return phase = .unavailable
        }
        await loadPrevious()
    }

    private func show(_ list: [LiveExercise], name: String?) {
        self.name = name
        exercises = list
        for (index, exercise) in list.enumerated() { sources[exercise.id] = (index: index, exerciseId: exercise.exerciseId) }
        phase = list.isEmpty ? .unavailable : .ready
    }

    private func loadPrevious() async {
        for exercise in exercises where exercise.previous == nil && !exercise.exerciseId.isEmpty {
            guard let fresh: Fresh<ExerciseProgression> = try? await context.reader.fetch(Endpoints.exerciseProgression(exercise.exerciseId, limit: 5))
            else { continue }
            guard let index = exercises.firstIndex(where: { $0.id == exercise.id }) else { continue }
            if exercises[index].info == nil { exercises[index].info = fresh.value.exercise.map(LiveExerciseInfo.init) }
            guard let previous = LivePrevious(fresh.value, excluding: nil) else { continue }
            exercises[index].previous = previous
            suggest(index)
        }
        await loadTrends()
    }

    /// Les charges qui bloquent arrivent après : la liste s'affiche sans les attendre.
    private func loadTrends() async {
        guard exercises.contains(where: { $0.kind == .strength && $0.previous != nil && $0.previous?.trend == nil }) else { return }
        if trends == nil { trends = await LoadTrend.load(reader: context.reader, today: context.today) }
        for index in exercises.indices where exercises[index].previous?.trend == nil {
            guard let trend = trends?[exercises[index].exerciseId], exercises[index].previous != nil else { continue }
            exercises[index].previous?.trend = trend
            suggest(index)
        }
    }

    private func suggest(_ index: Int) {
        let exercise = exercises[index]
        // Une charge prescrite (coach, séance préparée) passe avant notre proposition.
        guard let previous = exercise.previous, exercise.kind == .strength,
              !exercise.sets.contains(where: { $0.isPersisted && $0.weightKg != nil }) else { return }
        let next = LoadSuggestion.next(after: previous, target: exercise.target?.setTarget, increment: exercise.loadStepKg)
        suggestions[exercise.id] = next?.reason == .lighter ? usual(exercise) : next
        // Le haut de la fourchette est atteint : rien ne bloque, on alourdit.
        if let trend = previous.trend, trend.kind != .comeBack, next?.reason != .topOfRange { stalls[exercise.id] = trend }
    }

    /// La proposition ordinaire, sans tenir compte du blocage.
    private func usual(_ exercise: LiveExercise) -> LoadSuggestion? {
        LoadSuggestion.next(lastWeightKg: exercise.previous?.weightKg, lastReps: exercise.previous?.reps,
                            target: exercise.target?.setTarget, increment: exercise.loadStepKg)
    }

    public func isLighter(_ exercise: LiveExercise) -> Bool { suggestions[exercise.id]?.reason == .lighter }

    /// Prend la séance plus légère, ou y renonce.
    public func toggleLighter(_ exercise: LiveExercise) {
        guard let trend = stalls[exercise.id], trend.kind == .tired else { return }
        suggestions[exercise.id] = isLighter(exercise) ? usual(exercise)
            : LoadSuggestion(weightKg: trend.lighterKg, reps: trend.reps, reason: .lighter)
    }

    // MARK: Ajuster

    public func move(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().map { exercises[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { exercises.remove(at: index) }
        exercises.insert(contentsOf: moving, at: max(0, min(destination - before, exercises.count)))
    }

    /// Retire un exercice ; il en reste toujours un.
    public func remove(_ id: String) {
        guard exercises.count > 1 else { return }
        exercises.removeAll { $0.id == id }
        if warmup == nil { addsWarmup = false }
    }

    public func replace(_ id: String, with exercise: Exercise) async {
        guard let index = exercises.firstIndex(where: { $0.id == id }), exercises[index].exerciseId != exercise.id else { return }
        let old = exercises[index]
        let info = LiveExerciseInfo(exercise)
        exercises[index] = LiveExercise(id: old.id, exerciseId: exercise.id, name: exercise.displayName ?? "", restSec: old.restSec,
                                        supersetGroup: old.supersetGroup, target: old.target,
                                        sets: LiveWorkoutModel.plannedSets(for: LiveExerciseKind(info: info), count: old.sets.count,
                                                                           reps: old.target?.setTarget.minimumReps), info: info)
        suggestions[id] = nil
        stalls[id] = nil
        replaced.insert(id)
        await loadPrevious()
    }

    // MARK: Ce que montre l'écran

    /// La charge du jour : celle proposée, sinon celle de la dernière fois ou du programme.
    public func weightKg(of exercise: LiveExercise) -> Double? {
        suggestions[exercise.id]?.weightKg ?? exercise.sets.first?.weightKg ?? exercise.previous?.weightKg
    }

    /// Ce que la charge gagne depuis la dernière fois (« +2,5 kg »).
    public func increaseKg(of exercise: LiveExercise) -> Double? {
        guard let suggestion = suggestions[exercise.id], let last = exercise.previous?.weightKg, suggestion.weightKg > last else { return nil }
        return ((suggestion.weightKg - last) * 100).rounded() / 100
    }

    /// La lettre d'un exercice enchaîné avec d'autres ; nil s'il est seul.
    public func letter(of exercise: LiveExercise) -> String? {
        guard let group = exercise.supersetGroup, !group.isEmpty else { return nil }
        let members = exercises.filter { $0.supersetGroup == group }
        guard members.count > 1, let place = members.firstIndex(where: { $0.id == exercise.id }) else { return nil }
        return LiveRound.letter(place)
    }

    /// L'échauffement proposé : celui du premier exercice chargé, s'il n'en a pas déjà un.
    public var warmup: (exercise: LiveExercise, steps: [WarmupStep])? {
        guard let first = exercises.first(where: { $0.kind == .strength }), let weight = weightKg(of: first),
              !first.sets.contains(where: { $0.setType == .warmup }) else { return nil }
        let steps = WarmupPlan.steps(forWorkingWeight: weight, increment: first.loadStepKg)
        return steps.isEmpty ? nil : (first, steps)
    }

    /// La durée probable, en secondes.
    public var estimatedSec: TimeInterval {
        var total: TimeInterval = 0
        for exercise in exercises {
            let sets = Double(exercise.sets.count)
            switch exercise.kind {
            case .cardio:
                total += exercise.previous?.cardio?.durationSec ?? 20 * 60
            case .strength, .hold:
                let group = exercise.supersetGroup.map { group in exercises.filter { $0.supersetGroup == group } } ?? [exercise]
                // Dans un superset, le repos ne vient qu'au bout du tour.
                let rests = group.last?.id == exercise.id
                let rest = group.compactMap(\.restSec).max() ?? LiveWorkoutAssumptions.defaultRestSec
                total += sets * (45 + (rests ? rest : 0)) + 60
            }
        }
        return total
    }

    /// Ce que le moteur doit appliquer en démarrant.
    public var preparation: WorkoutPreparation? {
        guard phase == .ready else { return nil }
        let warmed = addsWarmup ? warmup : nil
        return WorkoutPreparation(items: exercises.compactMap { exercise in
            guard let source = sources[exercise.id] else { return nil }
            let suggestion = suggestions[exercise.id]
            return WorkoutPreparation.Item(sourceIndex: source.index, sourceExerciseId: source.exerciseId,
                                           replacement: replaced.contains(exercise.id) ? exercise : nil, previous: exercise.previous,
                                           weightKg: suggestion?.weightKg ?? exercise.previous?.weightKg, reps: suggestion?.reps,
                                           warmup: warmed?.exercise.id == exercise.id ? warmed?.steps ?? [] : [])
        })
    }
}

/// La charge conseillée la prochaine fois, d'après ce qu'on vient de faire.
public struct NextTimeSuggestion: Equatable, Identifiable, Sendable {
    public var exerciseId: String
    public var name: String
    public var weightKg: Double
    public var reps: Int

    public var id: String { exerciseId }

    /// Seulement les exercices qui ont une cible et de quoi progresser.
    public static func list(_ state: LiveWorkoutState, limit: Int = 4) -> [NextTimeSuggestion] {
        var seen: Set<String> = []
        let all = state.exercises.compactMap { exercise -> NextTimeSuggestion? in
            guard exercise.kind == .strength, seen.insert(exercise.exerciseId).inserted else { return nil }
            let done = exercise.sets.filter { $0.completed && $0.setType != .warmup }
            guard let best = done.max(by: { ($0.weightKg ?? 0, $0.reps ?? 0) < ($1.weightKg ?? 0, $1.reps ?? 0) }),
                  let next = afterLighter(exercise, best: best)
                    ?? LoadSuggestion.next(lastWeightKg: best.weightKg, lastReps: best.reps, target: exercise.target?.setTarget,
                                           increment: exercise.loadStepKg), next.reason != .repeatLast else { return nil }
            return NextTimeSuggestion(exerciseId: exercise.exerciseId, name: exercise.name, weightKg: next.weightKg, reps: next.reps)
        }
        return Array(all.prefix(limit))
    }

    /// Après la séance plus légère, la prochaine revient à la charge d'avant.
    private static func afterLighter(_ exercise: LiveExercise, best: LiveSet) -> LoadSuggestion? {
        guard let trend = exercise.previous?.trend, trend.kind == .tired, let weight = best.weightKg,
              weight < trend.stalledKg, weight >= trend.stalledKg * 0.75 else { return nil }
        return LoadSuggestion(weightKg: trend.stalledKg, reps: trend.reps, reason: .comeBack)
    }
}
