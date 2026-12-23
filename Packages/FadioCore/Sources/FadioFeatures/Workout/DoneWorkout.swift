import Foundation

// Une séance faite, telle qu'on la relit : la mienne (historique) ou celle partagée par quelqu'un. Les deux
// écrans montrent la même chose : supersets regroupés, repos, et le cardio avec ses propres chiffres.

/// Une série faite.
public struct DoneSet: Equatable, Identifiable, Sendable {
    public var id: Int
    public var weightKg: Double?
    public var reps: Int?
    public var durationSec: Double?
    public var distanceKm: Double?
    public var avgHr: Double?
    public var maxHr: Double?
    public var caloriesBurned: Double?
    public var elevationGainM: Double?
    public var inclinePct: Double?
    public var restSec: Double?
    public var rpe: Double?
    public var type: WorkoutSetType
    public var isCompleted: Bool

    public init(id: Int, weightKg: Double? = nil, reps: Int? = nil, durationSec: Double? = nil, distanceKm: Double? = nil,
                avgHr: Double? = nil, maxHr: Double? = nil, caloriesBurned: Double? = nil, elevationGainM: Double? = nil,
                inclinePct: Double? = nil, restSec: Double? = nil, rpe: Double? = nil, type: WorkoutSetType = .normal,
                isCompleted: Bool = true) {
        self.id = id
        // La base garde 0 pour « non renseigné » : ni « 0 kg », ni « × 0 », ni « 0 bpm ».
        self.weightKg = Self.present(weightKg)
        self.reps = reps.flatMap { $0 > 0 ? $0 : nil }
        self.durationSec = Self.present(durationSec)
        self.distanceKm = Self.present(distanceKm)
        self.avgHr = Self.present(avgHr)
        self.maxHr = Self.present(maxHr)
        self.caloriesBurned = Self.present(caloriesBurned)
        self.elevationGainM = Self.present(elevationGainM)
        self.inclinePct = Self.present(inclinePct)
        self.restSec = Self.present(restSec)
        self.rpe = rpe
        self.type = type
        self.isCompleted = isCompleted
    }

    /// Une série de la progression d'un exercice.
    public init(progression set: ProgressionSet) {
        self.init(id: set.setIndex ?? 0, weightKg: set.weightKg, reps: set.reps, durationSec: set.durationSec,
                  distanceKm: set.distanceKm, type: set.isWarmup == true ? .warmup : .normal)
    }

    private static func present(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }

    /// L'allure, déduite de la distance et de la durée (jamais enregistrée), en secondes par kilomètre.
    public var paceSecPerKm: Double? {
        guard let durationSec, let distanceKm else { return nil }
        return durationSec / distanceKm
    }

    /// Une série sans charge ni répétitions : course, vélo, gainage…
    public var isTimed: Bool { weightKg == nil && reps == nil && (durationSec != nil || distanceKm != nil) }
}

public struct DoneExercise: Equatable, Identifiable, Sendable {
    public var id: String
    /// L'exercice du catalogue (pour ouvrir sa progression).
    public var exerciseId: String?
    public var name: String
    public var restSec: Double?
    public var supersetGroup: String?
    public var sets: [DoneSet]

    public init(id: String, exerciseId: String? = nil, name: String, restSec: Double? = nil, supersetGroup: String? = nil,
                sets: [DoneSet] = []) {
        self.id = id
        self.exerciseId = exerciseId
        self.name = name
        self.restSec = restSec.flatMap { $0 > 0 ? $0 : nil }
        self.supersetGroup = supersetGroup.flatMap { $0.isEmpty ? nil : $0 }
        self.sets = sets
    }

    /// Le repos commun à toutes les séries (dit une fois, en haut) ; nil s'il change d'une série à l'autre.
    public var sharedRestSec: Double? {
        let own = Set(sets.compactMap(\.restSec))
        if own.isEmpty { return restSec }
        guard own.count == 1, sets.allSatisfy({ $0.restSec != nil }) else { return nil }
        return own.first
    }

    /// Le repos à dire sur cette série, quand il n'est pas le même partout.
    public func rest(of set: DoneSet) -> Double? {
        sharedRestSec == nil ? (set.restSec ?? restSec) : nil
    }
}

/// Un exercice seul, ou plusieurs enchaînés (superset, triset, circuit).
public struct DoneBlock: Equatable, Identifiable, Sendable {
    public struct Member: Equatable, Identifiable, Sendable {
        /// « A », « B », « C »… dans l'ordre de la séance.
        public var letter: String
        public var exercise: DoneExercise
        public var id: String { exercise.id }
    }

    public var members: [Member]
    public var id: String { members.first?.id ?? "" }
    public var isGroup: Bool { members.count > 1 }

    /// Le repos après chaque tour, s'il est le même pour tout le groupe.
    public var roundRestSec: Double? {
        guard isGroup else { return nil }
        let rests = Set(members.compactMap(\.exercise.sharedRestSec))
        return rests.count == 1 ? rests.first : nil
    }
}

public enum DoneWorkout {
    /// Les exercices réunis par superset, à la place du premier du groupe.
    public static func blocks(_ exercises: [DoneExercise]) -> [DoneBlock] {
        var order: [String] = []
        var groups: [String: [DoneExercise]] = [:]
        for (index, exercise) in exercises.enumerated() {
            let key = exercise.supersetGroup.map { "group-\($0)" } ?? "single-\(index)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(exercise)
        }
        return order.map { key in
            DoneBlock(members: (groups[key] ?? []).enumerated().map { DoneBlock.Member(letter: letter($0.offset), exercise: $0.element) })
        }
    }

    public static func exercises(of session: WorkoutSession) -> [DoneExercise] {
        session.sortedExercises.map { exercise in
            DoneExercise(id: exercise.id, exerciseId: exercise.exerciseId, name: exercise.name ?? "—", restSec: exercise.restSecDefault,
                         supersetGroup: exercise.supersetGroup,
                         sets: exercise.sortedSets.enumerated().map { index, set in
                             DoneSet(id: index, weightKg: set.weightKg, reps: set.reps, durationSec: set.durationSec,
                                     distanceKm: set.distanceKm, avgHr: set.avgHr, maxHr: set.maxHr,
                                     caloriesBurned: set.caloriesBurned, elevationGainM: set.elevationGainM,
                                     inclinePct: set.avgInclinePct, restSec: set.restSec, rpe: set.rpe, type: set.setTypeValue,
                                     isCompleted: set.isCompleted)
                         })
        }
    }

    public static func exercises(of detail: SharedWorkoutDetail) -> [DoneExercise] {
        detail.exercises.enumerated().map { index, exercise in
            DoneExercise(id: "\(index)", exerciseId: exercise.exerciseId, name: exercise.name ?? "—", restSec: exercise.restSecDefault,
                         supersetGroup: exercise.supersetGroup,
                         sets: exercise.sets.enumerated().map { index, set in
                             DoneSet(id: index, weightKg: set.weightKg, reps: set.reps.map { Int($0.rounded()) },
                                     durationSec: set.durationSec, distanceKm: set.distanceKm, avgHr: set.avgHr, maxHr: set.maxHr,
                                     caloriesBurned: set.caloriesBurned, elevationGainM: set.elevationGainM, restSec: set.restSec,
                                     type: set.setType.flatMap { WorkoutSetType(rawValue: $0.lowercased()) } ?? .normal)
                         })
        }
    }

    private static func letter(_ index: Int) -> String {
        index < 26 ? String(UnicodeScalar(UInt8(65 + index))) : String(index + 1)
    }
}
