import Foundation
import Observation

/// Tout ce que l'écran de fin a recueilli, prêt à être envoyé.
public struct WorkoutCompletion: Equatable, Sendable {
    public var name: String?
    public var notes: String?
    /// Le jour où la séance a commencé, dans le fuseau du profil.
    public var day: DayKey
    public var startedAt: Date
    public var durationSec: TimeInterval
    public var energy: WorkoutEnergy?
    public var shares: Bool
    public var shareNote: String?

    public init(name: String?, notes: String? = nil, day: DayKey, startedAt: Date, durationSec: TimeInterval, energy: WorkoutEnergy? = nil,
                shares: Bool = false, shareNote: String? = nil) {
        self.name = name
        self.notes = notes
        self.day = day
        self.startedAt = startedAt
        self.durationSec = durationSec
        self.energy = energy
        self.shares = shares
        self.shareNote = shareNote
    }

    public var endedAt: Date { startedAt.addingTimeInterval(durationSec) }

    /// Le jour, les horaires et la durée. Le brouillon du serveur est remplacé en entier : on part donc de celui qu'on a lu.
    func timesPatch(draft: JSONValue?, now: Date) -> WorkoutSessionPatch {
        var fields: [String: JSONValue] = [:]
        if case .object(let known)? = draft { fields = known }
        fields["manualDurationSec"] = .number(durationSec.rounded())
        fields["manualDurationUpdatedAt"] = .string(WorkoutDates.string(now))
        let end = WorkoutDates.string(endedAt)
        return WorkoutSessionPatch(entryDate: day, startedAt: WorkoutDates.string(startedAt), endedAt: end, completedAt: end, draftState: .object(fields))
    }
}

/// Un record battu pendant la séance, reconnu sur l'iPhone (le serveur le confirmera).
public struct WorkoutNewRecord: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case weight, oneRepMax }
    public var exerciseId: String
    public var exerciseName: String
    public var kind: Kind
    public var weightKg: Double
    public var reps: Int
    /// L'ancien record, dans la même mesure.
    public var previous: Double

    public var id: String { exerciseId }
}

/// L'écran de fin de séance : le même sert à terminer la séance en cours et à corriger une séance passée.
@MainActor
@Observable
public final class FinishWorkoutModel: Identifiable {
    public enum EnergyMode: Equatable, Sendable { case automatic, manual }

    public enum Problem: Equatable, Sendable {
        /// La fin tomberait dans le futur.
        case endsInFuture
        /// Plus courte que les tours chronométrés qu'elle contient.
        case shorterThanLaps(TimeInterval)
        /// Mode manuel sans valeur.
        case missingCalories
        /// Le calcul automatique ne peut rien donner.
        case noEstimate(WorkoutCalorieGap)
    }

    public var name: String
    public var notes: String
    public private(set) var startedAt: Date
    public private(set) var durationSec: TimeInterval
    public var mode: EnergyMode
    public var intensity: WorkoutIntensity
    public var manualCalories: Double?
    /// Les pas faits pendant la séance (proposé seulement s'il y a du cardio).
    public var steps: Double?
    public var shares = true
    public var shareNote = ""

    public private(set) var weightKg: Double?
    public private(set) var isLoadingWeight = true
    public private(set) var newRecords: [WorkoutNewRecord] = []
    public private(set) var isSaving = false

    /// Vrai pour une séance déjà enregistrée, qu'on corrige.
    public let isEditing: Bool
    public let exercises: [CalorieExercise]
    public let muscles: [MuscleShare]
    public let suggestion: WorkoutNameSuggestion?
    public let completedSets: Int
    public let volumeKg: Double
    public let distanceKm: Double
    /// Les séries prévues jamais validées : elles ne seront pas gardées.
    public let skippedSets: Int
    /// Le temps des tours chronométrés : la durée minimale.
    public let loggedDurationSec: TimeInterval

    private let context: FadioContext
    private let live: LiveWorkoutState?
    private let session: WorkoutSession?
    private var hasEditedStart = false
    private var hasChosenMode = false
    private let original: (startedAt: Date, durationSec: TimeInterval)
    /// Les calories telles qu'elles étaient à l'ouverture (séance passée).
    private let originalEnergy: (mode: EnergyMode, intensity: WorkoutIntensity, calories: Double?, steps: Double?)?

    /// Terminer la séance en cours. La durée se fige à l'ouverture de l'écran.
    public init(context: FadioContext, live: LiveWorkoutState) {
        self.context = context
        self.live = live
        session = nil
        isEditing = false
        exercises = CalorieExercise.list(live)
        muscles = MuscleFocus.shares(live)
        suggestion = WorkoutNameSuggestion.make(live)
        completedSets = live.completedSets
        volumeKg = live.completedVolumeKg
        distanceKm = live.completedDistanceKm
        skippedSets = live.totalSets - live.completedSets
        loggedDurationSec = live.loggedDurationSec.rounded()
        name = live.name ?? ""
        notes = live.notes ?? ""
        let now = context.now()
        let duration = max(1, live.loggedDurationSec.rounded(), live.elapsed(at: now).rounded())
        durationSec = duration
        startedAt = now.addingTimeInterval(-duration)
        original = (now.addingTimeInterval(-duration), duration)
        originalEnergy = nil
        mode = .automatic
        intensity = WorkoutCalories.suggestedIntensity(exercises)
    }

    /// Corriger une séance passée.
    public init(context: FadioContext, session: WorkoutSession) {
        self.context = context
        self.session = session
        live = nil
        isEditing = true
        exercises = CalorieExercise.list(session)
        muscles = MuscleFocus.shares(session)
        suggestion = nil
        let done = (session.exercises ?? []).flatMap { $0.sets ?? [] }.filter(\.isCompleted)
        completedSets = done.count
        volumeKg = done.filter { $0.setTypeValue != .warmup }.reduce(0) { $0 + Double($1.reps ?? 0) * ($1.weightKg ?? 0) }
        distanceKm = done.reduce(0) { $0 + ($1.distanceKm ?? 0) }
        skippedSets = 0
        let logged = done.reduce(0) { $0 + ($1.durationSec ?? 0) }.rounded()
        loggedDurationSec = logged
        name = session.name ?? ""
        notes = session.notes ?? ""
        let end = WorkoutDates.parse(session.finishedAt ?? session.completedAt)
        let start = WorkoutDates.parse(session.startedAt)
        let measured = start.flatMap { start in end.map { $0.timeIntervalSince(start) } }
        let known = session.draftState?["manualDurationSec"]?.numberValue ?? session.durationSec ?? measured
        let duration = max(1, logged, (known ?? 0).rounded())
        let begin = start ?? end?.addingTimeInterval(-duration)
            ?? session.entryDay.map { context.startOfDay($0).addingTimeInterval(12 * 3_600) } ?? context.now().addingTimeInterval(-duration)
        durationSec = duration
        startedAt = begin
        original = (begin, duration)
        let calories = MeasuredValues.present(session.energy?.activeCalories)
        let isManual = calories != nil && session.energy?.sourceValue != .automatic
        mode = isManual ? .manual : .automatic
        let level = session.energy?.intensityValue ?? WorkoutCalories.suggestedIntensity(exercises)
        intensity = level
        originalEnergy = (isManual ? .manual : .automatic, level, calories, MeasuredValues.present(session.energy?.sessionSteps))
        hasChosenMode = isManual
        manualCalories = isManual ? calories : nil
        steps = MeasuredValues.present(session.energy?.sessionSteps)
        shares = false
        hasEditedStart = true
    }

    /// Le poids du profil (pour le calcul) et les records déjà connus (pour repérer ceux qu'on vient de battre).
    public func load() async {
        if let profile: Fresh<UserProfile> = try? await context.reader.fetch(Endpoints.me()) {
            weightKg = MeasuredValues.present(profile.value.currentWeightKg) ?? MeasuredValues.present(profile.value.referenceWeightKg)
        }
        isLoadingWeight = false
        // Sans poids, le calcul est impossible : on passe en manuel, avec l'explication à l'écran.
        if weightKg == nil, !hasChosenMode { mode = .manual }
        guard let live else { return }
        if let known: Fresh<PersonalRecordList> = try? await context.reader.fetch(Endpoints.personalRecords(limit: 100)) {
            newRecords = Self.newRecords(live, known: known.value.records)
        }
    }

    // MARK: Horaires

    public var endsAt: Date { startedAt.addingTimeInterval(durationSec) }

    /// Change le début (jour ou heure) ; la durée reste.
    public func setStart(_ date: Date) {
        hasEditedStart = true
        startedAt = date
    }

    /// Change la durée. Tant qu'on n'a pas touché au début, c'est lui qui bouge : la séance finit bien maintenant.
    public func setDuration(_ seconds: TimeInterval) {
        let end = endsAt
        durationSec = max(1, seconds.rounded())
        if !hasEditedStart { startedAt = end.addingTimeInterval(-durationSec) }
    }

    // MARK: Calories

    public func chooseMode(_ new: EnergyMode) {
        hasChosenMode = true
        // On part de l'estimation plutôt que d'un champ vide.
        if new == .manual, manualCalories == nil, let estimate { manualCalories = estimate.activeCalories }
        mode = new
    }

    public var hasCardio: Bool { WorkoutCalories.hasCardio(exercises) }

    public func estimate(for intensity: WorkoutIntensity) -> Result<WorkoutCalorieEstimate, WorkoutCalorieGap> {
        WorkoutCalories.estimate(exercises, weightKg: weightKg, durationSec: durationSec, intensity: intensity)
    }

    public var estimate: WorkoutCalorieEstimate? { try? estimate(for: intensity).get() }

    /// Les calories qui seront enregistrées.
    public var calories: Double? {
        mode == .manual ? MeasuredValues.present(manualCalories)?.rounded() : estimate?.activeCalories
    }

    private var energy: WorkoutEnergy? {
        let steps = hasCardio ? MeasuredValues.present(steps)?.rounded() : nil
        switch mode {
        case .manual:
            guard let value = calories, value >= 1 else { return nil }
            return WorkoutEnergy(activeCalories: value, intensity: intensity, source: .manual, sessionSteps: steps)
        case .automatic:
            guard let estimate else { return nil }
            return WorkoutEnergy(activeCalories: estimate.activeCalories, intensity: intensity, source: .automatic, sessionSteps: steps,
                                 details: JSONValue.from(estimate))
        }
    }

    // MARK: Enregistrer

    public var problem: Problem? {
        // Une minute de marge, comme le serveur : les horloges ne tombent jamais juste.
        if endsAt > context.now().addingTimeInterval(60) { return .endsInFuture }
        if durationSec < loggedDurationSec { return .shorterThanLaps(loggedDurationSec) }
        if mode == .manual, (calories ?? 0) < 1 { return .missingCalories }
        if mode == .automatic, case .failure(let gap) = estimate(for: intensity) { return .noEstimate(gap) }
        return nil
    }

    public var canSave: Bool { completedSets > 0 && !isSaving && !isLoadingWeight && problem == nil }

    /// `fallbackName` : le nom à donner si le champ est vide (le serveur en veut toujours un).
    public func completion(fallbackName: String) -> WorkoutCompletion {
        let clean = Self.clean(name, limit: 140) ?? Self.clean(fallbackName, limit: 140)
        return WorkoutCompletion(name: clean, notes: Self.clean(notes, limit: 2_000), day: context.day(for: startedAt), startedAt: startedAt,
                                 durationSec: durationSec, energy: energy, shares: shares, shareNote: shares ? Self.clean(shareNote, limit: 500) : nil)
    }

    /// Termine la séance en cours. Rend son identifiant, pour le bilan.
    public func finish(with engine: LiveWorkoutModel, fallbackName: String) async -> String? {
        guard !isEditing, canSave else { return nil }
        isSaving = true
        defer { isSaving = false }
        return await engine.finish(completion(fallbackName: fallbackName))
    }

    /// Enregistre les corrections d'une séance passée ; n'envoie que ce qui a changé.
    public func saveEdits(fallbackName: String) async throws {
        guard let session, canSave else { return }
        isSaving = true
        defer { isSaving = false }
        let done = completion(fallbackName: fallbackName)
        var patch = WorkoutSessionPatch()
        if startedAt != original.startedAt || durationSec != original.durationSec {
            patch = done.timesPatch(draft: session.draftState, now: context.now())
        }
        if done.name != session.name { patch.name = done.name }
        if done.notes != Self.clean(session.notes ?? "", limit: 2_000) { patch.notes = .some(done.notes) }
        if patch != WorkoutSessionPatch() {
            try await context.writer.enqueue(Endpoints.updateWorkoutSession(session.id, patch), label: done.name)
        }
        // Comparé à ce que l'écran montrait en s'ouvrant : le serveur ne connaît pas toujours l'intensité.
        let isSameEnergy = originalEnergy.map {
            $0.mode == mode && $0.intensity == intensity && $0.calories == done.energy?.activeCalories && $0.steps == done.energy?.sessionSteps
        } ?? false
        if let energy = done.energy, !isSameEnergy {
            try await context.writer.enqueue(Endpoints.updateWorkoutEnergy(session.id, energy), label: done.name)
        }
    }

    private static func clean(_ text: String, limit: Int) -> String? {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        return clean.isEmpty ? nil : clean
    }

    /// Les records battus : la charge la plus lourde d'abord, sinon le 1RM estimé. Un exercice sans record connu n'en bat aucun.
    static func newRecords(_ state: LiveWorkoutState, known: [PersonalRecord]) -> [WorkoutNewRecord] {
        func best(_ exerciseId: String, _ types: Set<String>) -> Double? {
            known.filter { $0.exerciseId == exerciseId && types.contains($0.type ?? "") }.compactMap(\.value).max()
        }
        var seen: Set<String> = []
        return state.exercises.compactMap { exercise -> WorkoutNewRecord? in
            guard seen.insert(exercise.exerciseId).inserted else { return nil }
            let sets = state.exercises.filter { $0.exerciseId == exercise.exerciseId }.flatMap(\.sets)
                .filter { $0.completed && $0.setType != .warmup && ($0.weightKg ?? 0) > 0 && ($0.reps ?? 0) > 0 }
            func strength(_ set: LiveSet) -> Double { OneRepMax.epley(weightKg: set.weightKg ?? 0, reps: set.reps ?? 0) }
            if let top = sets.max(by: { ($0.weightKg ?? 0, $0.reps ?? 0) < ($1.weightKg ?? 0, $1.reps ?? 0) }), let weight = top.weightKg,
               let old = best(exercise.exerciseId, ["max_weight_kg", "weight"]), weight > old + 0.001 {
                return WorkoutNewRecord(exerciseId: exercise.exerciseId, exerciseName: exercise.name, kind: .weight, weightKg: weight,
                                        reps: top.reps ?? 0, previous: old)
            }
            if let top = sets.max(by: { strength($0) < strength($1) }),
               let old = best(exercise.exerciseId, ["best_e1rm_kg", "e1rm"]), strength(top) > old + 0.05 {
                return WorkoutNewRecord(exerciseId: exercise.exerciseId, exerciseName: exercise.name, kind: .oneRepMax, weightKg: top.weightKg ?? 0,
                                        reps: top.reps ?? 0, previous: old)
            }
            return nil
        }
    }
}
