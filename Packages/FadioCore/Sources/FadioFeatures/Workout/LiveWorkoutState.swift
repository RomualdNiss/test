import Foundation

/// Une série de la séance en direct, telle que l'iPhone la connaît.
public struct LiveSet: Codable, Equatable, Identifiable, Sendable {
    /// Identifiant serveur, ou `LocalID` (texte) tant que la file ne l'a pas résolu, ou identifiant provisoire
    /// (`plan-…`) pour une série prévue qui n'existe que sur l'iPhone.
    public var id: String
    public var weightKg: Double?
    public var reps: Int?
    public var setType: WorkoutSetType
    public var completed: Bool
    public var completedAt: Date?
    /// Vrai si la série existe côté serveur (ou est en route dans la file).
    public var isPersisted: Bool
    /// Effort ressenti (RPE 6 à 10), envoyé avec la série (facultatif pour relire les séances gardées avant ce champ).
    public var rpe: Double?

    public init(id: String = LiveSet.plannedID(), weightKg: Double? = nil, reps: Int? = nil, setType: WorkoutSetType = .normal,
                completed: Bool = false, completedAt: Date? = nil, isPersisted: Bool = false, rpe: Double? = nil) {
        self.rpe = rpe
        self.id = id
        self.weightKg = weightKg
        self.reps = reps
        self.setType = setType
        self.completed = completed
        self.completedAt = completedAt
        self.isPersisted = isPersisted
    }

    public static func plannedID() -> String { "plan-" + UUID().uuidString.lowercased() }
}

/// La cible d'un exercice (programme), en forme enregistrable.
public struct LiveTarget: Codable, Equatable, Sendable {
    public var sets: Int?
    public var repMin: Int?
    public var repMax: Int?

    public init(sets: Int? = nil, repMin: Int? = nil, repMax: Int? = nil) {
        self.sets = sets
        self.repMin = repMin
        self.repMax = repMax
    }

    public var setTarget: SetTarget { SetTarget(sets: sets, repRangeMin: repMin, repRangeMax: repMax) }
}

/// Ce qu'on a fait la dernière fois sur cet exercice (meilleure série, d'après `/progression`).
public struct LivePrevious: Codable, Equatable, Sendable {
    public var weightKg: Double?
    public var reps: Int?
    public var day: DayKey?

    public init(weightKg: Double? = nil, reps: Int? = nil, day: DayKey? = nil) {
        self.weightKg = weightKg
        self.reps = reps
        self.day = day
    }
}

/// Un exercice de la séance en direct.
public struct LiveExercise: Codable, Equatable, Identifiable, Sendable {
    /// Identifiant de l'exercice DE LA SÉANCE (serveur ou `LocalID`).
    public var id: String
    /// L'exercice du catalogue.
    public var exerciseId: String
    public var name: String
    /// Repos après une série, en secondes (nil : repos par défaut).
    public var restSec: Double?
    public var supersetGroup: String?
    public var target: LiveTarget?
    public var previous: LivePrevious?
    public var notes: String?
    public var sets: [LiveSet]

    public init(id: String, exerciseId: String, name: String, restSec: Double? = nil, supersetGroup: String? = nil,
                target: LiveTarget? = nil, previous: LivePrevious? = nil, notes: String? = nil, sets: [LiveSet] = []) {
        self.id = id
        self.exerciseId = exerciseId
        self.name = name
        self.restSec = restSec
        self.supersetGroup = supersetGroup
        self.target = target
        self.previous = previous
        self.notes = notes
        self.sets = sets
    }

    public var completedSets: Int { sets.filter(\.completed).count }
    public var firstIncompleteIndex: Int? { sets.firstIndex { !$0.completed } }
    public var isDone: Bool { !sets.isEmpty && firstIncompleteIndex == nil }
}

/// Le repos en cours.
public struct RestTimer: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var endsAt: Date

    public init(startedAt: Date, endsAt: Date) {
        self.startedAt = startedAt
        self.endsAt = endsAt
    }

    public var duration: TimeInterval { endsAt.timeIntervalSince(startedAt) }

    public func remaining(at now: Date) -> TimeInterval { max(0, endsAt.timeIntervalSince(now)) }

    public func isOver(at now: Date) -> Bool { now >= endsAt }

    /// Allonge (ou raccourcit) le repos, sans le faire finir avant maintenant.
    public func adjusted(by seconds: TimeInterval, now: Date) -> RestTimer {
        RestTimer(startedAt: startedAt, endsAt: max(now, endsAt.addingTimeInterval(seconds)))
    }
}

/// Où l'on en est : l'exercice et la série à faire.
public struct LivePosition: Equatable, Sendable {
    public let exerciseIndex: Int
    public let setIndex: Int
}

/// Tout l'état d'une séance en direct : enregistré sur disque après chaque geste.
public struct LiveWorkoutState: Codable, Equatable, Sendable {
    public var sessionId: String
    public var name: String?
    public var day: DayKey
    public var startedAt: Date
    public var pausedAt: Date?
    public var pausedTotal: TimeInterval
    public var sourceRoutineId: String?
    public var sourceRoutineDayId: String?
    public var exercises: [LiveExercise]
    /// L'exercice en cours (id de l'exercice de séance).
    public var currentExerciseID: String?
    public var rest: RestTimer?
    /// Vrai si la séance a été créée sur l'iPhone à partir d'un jour de programme, et qu'il faut vérifier
    /// une fois en ligne que le serveur n'a pas recopié les exercices du jour (voir `LiveWorkoutAssumptions`).
    public var needsRoutineReconcile: Bool
    /// Vrai si la séance était prévue sur le serveur avant d'être démarrée ici : l'abandonner la remet
    /// « prévue » au lieu de la supprimer (optionnel pour relire les séances gardées avant ce champ).
    public var wasPlanned: Bool?

    public init(sessionId: String, name: String?, day: DayKey, startedAt: Date, pausedAt: Date? = nil, pausedTotal: TimeInterval = 0,
                sourceRoutineId: String? = nil, sourceRoutineDayId: String? = nil, exercises: [LiveExercise] = [],
                currentExerciseID: String? = nil, rest: RestTimer? = nil, needsRoutineReconcile: Bool = false,
                wasPlanned: Bool? = nil) {
        self.sessionId = sessionId
        self.name = name
        self.day = day
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.pausedTotal = pausedTotal
        self.sourceRoutineId = sourceRoutineId
        self.sourceRoutineDayId = sourceRoutineDayId
        self.exercises = exercises
        self.currentExerciseID = currentExerciseID
        self.rest = rest
        self.needsRoutineReconcile = needsRoutineReconcile
        self.wasPlanned = wasPlanned
    }

    public var isPaused: Bool { pausedAt != nil }

    /// Durée effective (pauses déduites).
    public func elapsed(at now: Date) -> TimeInterval {
        let pausedNow = pausedAt.map { now.timeIntervalSince($0) } ?? 0
        return max(0, now.timeIntervalSince(startedAt) - pausedTotal - pausedNow)
    }

    public var completedSets: Int { exercises.reduce(0) { $0 + $1.completedSets } }
    public var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }

    public func index(ofExercise id: String) -> Int? { exercises.firstIndex { $0.id == id } }

    /// La série à faire maintenant : dans l'exercice courant s'il en reste, sinon la première série restante.
    public var position: LivePosition? {
        if let current = currentExerciseID, let e = index(ofExercise: current), let s = exercises[e].firstIncompleteIndex {
            return LivePosition(exerciseIndex: e, setIndex: s)
        }
        for (e, exercise) in exercises.enumerated() {
            if let s = exercise.firstIncompleteIndex { return LivePosition(exerciseIndex: e, setIndex: s) }
        }
        return nil
    }

    /// Les exercices d'un même superset, dans l'ordre de la séance.
    public func supersetMembers(of exerciseIndex: Int) -> [Int] {
        guard let group = exercises[exerciseIndex].supersetGroup, !group.isEmpty else { return [exerciseIndex] }
        return exercises.indices.filter { exercises[$0].supersetGroup == group }
    }

    /// Après une série faite dans `exerciseIndex` : l'exercice suivant et s'il faut se reposer avant.
    ///
    /// - Superset : on enchaîne sans repos les exercices du groupe qui n'ont pas fait ce tour (même si on a
    ///   commencé par le deuxième, machine prise) ; le repos vient à la fin du tour, puis on passe au premier
    ///   membre le moins avancé.
    /// - Sinon : repos, puis la série suivante du même exercice, ou l'exercice suivant qui en a encore.
    ///
    /// `setIndex` : la série qui vient d'être faite (sinon, la dernière faite de l'exercice).
    public func next(afterCompletingIn exerciseIndex: Int, setIndex: Int? = nil) -> (exerciseID: String?, rest: Bool) {
        let members = supersetMembers(of: exerciseIndex)
        if members.count > 1, let place = members.firstIndex(of: exerciseIndex) {
            let round = setIndex ?? (exercises[exerciseIndex].sets.lastIndex { $0.completed } ?? 0)
            // Le prochain membre (après celui-ci, puis depuis le début) qui n'a pas encore fait ce tour.
            for candidate in Array(members[(place + 1)...]) + Array(members[..<place]) {
                if let pending = exercises[candidate].firstIncompleteIndex, pending <= round {
                    return (exercises[candidate].id, false)
                }
            }
            // Fin du tour : repos, puis le membre le moins avancé (le premier du groupe à égalité).
            let pending = members.compactMap { member in exercises[member].firstIncompleteIndex.map { (member, $0) } }
            if let first = pending.min(by: { $0.1 < $1.1 }) {
                return (exercises[first.0].id, true)
            }
        } else if exercises[exerciseIndex].firstIncompleteIndex != nil {
            return (exercises[exerciseIndex].id, true)
        }
        // Exercice (ou superset) fini : le suivant dans l'ordre, puis depuis le début.
        let ordered = Array(exercises.indices[(exerciseIndex + 1)...]) + Array(exercises.indices[..<exerciseIndex])
        if let following = ordered.first(where: { exercises[$0].firstIncompleteIndex != nil }) {
            return (exercises[following].id, true)
        }
        return (nil, false)
    }
}

/// Hypothèses sur le comportement du serveur, regroupées ici.
public enum LiveWorkoutAssumptions {
    /// Repos par défaut entre deux séries (secondes).
    public static let defaultRestSec: Double = 90
    /// Séries prévues pour un exercice ajouté sans cible.
    public static let defaultPlannedSets = 3
}
