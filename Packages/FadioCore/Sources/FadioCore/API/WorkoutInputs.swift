import Foundation

// Corps d'écriture des séances. Les champs `nil` ne partent pas.
// `clientMutationId` et `clientUpdatedAt` servent au hors ligne (idempotence, conflit 409).

/// `POST /workouts/sessions` : une séance vide, ou tirée d'un jour de programme.
public struct WorkoutSessionInput: Encodable, Equatable, Sendable {
    public var name: String?
    public var entryDate: DayKey?
    public var status: WorkoutStatus?
    public var sourceRoutineId: String?
    public var sourceRoutineDayId: String?
    public var notes: String?
    public var clientMutationId: String?
    public var clientUpdatedAt: String?

    public init(name: String? = nil, entryDate: DayKey? = nil, status: WorkoutStatus? = nil, sourceRoutineId: String? = nil,
                sourceRoutineDayId: String? = nil, notes: String? = nil, clientMutationId: String? = nil, clientUpdatedAt: String? = nil) {
        self.name = name
        self.entryDate = entryDate
        self.status = status
        self.sourceRoutineId = sourceRoutineId
        self.sourceRoutineDayId = sourceRoutineDayId
        self.notes = notes
        self.clientMutationId = clientMutationId
        self.clientUpdatedAt = clientUpdatedAt
    }
}

/// `PATCH /workouts/sessions/:id` : nom, notes, date, horaires, état.
public struct WorkoutSessionPatch: Encodable, Equatable, Sendable {
    public var name: String?
    /// `.some(nil)` efface la note.
    public var notes: String??
    public var entryDate: DayKey?
    public var status: WorkoutStatus?
    public var startedAt: String?
    public var endedAt: String?
    public var completedAt: String?
    /// Remplace le brouillon du serveur en entier : partir de celui qu'on a lu.
    public var draftState: JSONValue?
    public var clientMutationId: String?
    public var clientUpdatedAt: String?

    public init(name: String? = nil, notes: String?? = nil, entryDate: DayKey? = nil, status: WorkoutStatus? = nil,
                startedAt: String? = nil, endedAt: String? = nil, completedAt: String? = nil, draftState: JSONValue? = nil,
                clientMutationId: String? = nil, clientUpdatedAt: String? = nil) {
        self.name = name
        self.notes = notes
        self.entryDate = entryDate
        self.status = status
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.completedAt = completedAt
        self.draftState = draftState
        self.clientMutationId = clientMutationId
        self.clientUpdatedAt = clientUpdatedAt
    }
}

/// Corps de `start`, `pause` et `resume`.
public struct WorkoutDeviceInput: Encodable, Equatable, Sendable {
    public var deviceId: String?
    public var clientMutationId: String?

    public init(deviceId: String? = nil, clientMutationId: String? = nil) {
        self.deviceId = deviceId
        self.clientMutationId = clientMutationId
    }
}

/// Corps de `finish` : la dépense de la séance s'ajoute à la journée.
public struct WorkoutFinishInput: Encodable, Equatable, Sendable {
    public var deviceId: String?
    public var energy: WorkoutEnergy?
    public var clientMutationId: String?

    public init(deviceId: String? = nil, energy: WorkoutEnergy? = nil, clientMutationId: String? = nil) {
        self.deviceId = deviceId
        self.energy = energy
        self.clientMutationId = clientMutationId
    }
}

/// `POST /workouts/sessions/:id/exercises`
public struct SessionExerciseInput: Encodable, Equatable, Sendable {
    public var exerciseId: String
    public var orderIndex: Int?
    public var targetSets: Int?
    public var restSecDefault: Double?
    /// `.some(nil)` envoie `null` (pas de superset), comme dans la doc.
    public var supersetGroup: String??
    public var notes: String?
    public var clientMutationId: String?

    public init(exerciseId: String, orderIndex: Int? = nil, targetSets: Int? = nil, restSecDefault: Double? = nil,
                supersetGroup: String?? = nil, notes: String? = nil, clientMutationId: String? = nil) {
        self.exerciseId = exerciseId
        self.orderIndex = orderIndex
        self.targetSets = targetSets
        self.restSecDefault = restSecDefault
        self.supersetGroup = supersetGroup
        self.notes = notes
        self.clientMutationId = clientMutationId
    }
}

/// `PATCH /workouts/sessions/:id/exercises/:sessionExerciseId` : notes, repos, superset.
/// Deux exercices du même `supersetGroup` forment un superset ; `.some(nil)` l'en retire.
public struct SessionExercisePatch: Encodable, Equatable, Sendable {
    /// `.some(nil)` efface la note.
    public var notes: String??
    public var restSecDefault: Double?
    public var supersetGroup: String??
    public var targetSets: Int?
    public var orderIndex: Int?
    public var clientMutationId: String?
    public var clientUpdatedAt: String?

    public init(notes: String?? = nil, restSecDefault: Double? = nil, supersetGroup: String?? = nil, targetSets: Int? = nil,
                orderIndex: Int? = nil, clientMutationId: String? = nil, clientUpdatedAt: String? = nil) {
        self.notes = notes
        self.restSecDefault = restSecDefault
        self.supersetGroup = supersetGroup
        self.targetSets = targetSets
        self.orderIndex = orderIndex
        self.clientMutationId = clientMutationId
        self.clientUpdatedAt = clientUpdatedAt
    }
}

/// Une série à créer ou à modifier (`POST`/`PATCH …/sets`), et l'élément d'une séance envoyée d'un bloc.
public struct SetInput: Encodable, Equatable, Sendable {
    public var setIndex: Int?
    public var reps: Int?
    public var weightKg: Double?
    public var rpe: Double?
    public var rir: Double?
    public var restSec: Double?
    public var setType: WorkoutSetType?
    public var completed: Bool?
    public var durationSec: Double?
    public var distanceKm: Double?
    public var tempo: String?
    public var partialReps: Int?
    public var isWarmup: Bool?
    public var isDropSet: Bool?
    public var isFailure: Bool?
    public var avgHr: Double?
    public var maxHr: Double?
    public var caloriesBurned: Double?
    public var steps: Double?
    public var elevationGainM: Double?
    public var avgInclinePct: Double?
    public var loggedAt: String?
    public var clientMutationId: String?
    public var clientUpdatedAt: String?

    public init(setIndex: Int? = nil, reps: Int? = nil, weightKg: Double? = nil, rpe: Double? = nil, rir: Double? = nil,
                restSec: Double? = nil, setType: WorkoutSetType? = nil, completed: Bool? = nil, durationSec: Double? = nil,
                distanceKm: Double? = nil, tempo: String? = nil, partialReps: Int? = nil, isWarmup: Bool? = nil,
                isDropSet: Bool? = nil, isFailure: Bool? = nil, avgHr: Double? = nil, maxHr: Double? = nil,
                caloriesBurned: Double? = nil, steps: Double? = nil, elevationGainM: Double? = nil, avgInclinePct: Double? = nil,
                loggedAt: String? = nil, clientMutationId: String? = nil, clientUpdatedAt: String? = nil) {
        self.setIndex = setIndex
        self.reps = reps
        self.weightKg = weightKg
        self.rpe = rpe
        self.rir = rir
        self.restSec = restSec
        self.setType = setType
        self.completed = completed
        self.durationSec = durationSec
        self.distanceKm = distanceKm
        self.tempo = tempo
        self.partialReps = partialReps
        self.isWarmup = isWarmup
        self.isDropSet = isDropSet
        self.isFailure = isFailure
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.caloriesBurned = caloriesBurned
        self.steps = steps
        self.elevationGainM = elevationGainM
        self.avgInclinePct = avgInclinePct
        self.loggedAt = loggedAt
        self.clientMutationId = clientMutationId
        self.clientUpdatedAt = clientUpdatedAt
    }
}

/// `POST /workouts/sessions/commit` : une séance faite hors ligne, envoyée d'un seul bloc.
public struct WorkoutCommitInput: Encodable, Equatable, Sendable {
    public struct Exercise: Encodable, Equatable, Sendable {
        public var exerciseId: String
        public var orderIndex: Int?
        public var restSecDefault: Double?
        public var supersetGroup: String?
        public var notes: String?
        public var sets: [SetInput]

        public init(exerciseId: String, orderIndex: Int? = nil, restSecDefault: Double? = nil, supersetGroup: String? = nil,
                    notes: String? = nil, sets: [SetInput]) {
            self.exerciseId = exerciseId
            self.orderIndex = orderIndex
            self.restSecDefault = restSecDefault
            self.supersetGroup = supersetGroup
            self.notes = notes
            self.sets = sets
        }
    }

    public var localSessionId: String
    /// Toujours envoyé (`null` si la séance n'existe pas encore côté serveur), comme dans la doc.
    public var sessionId: String?
    public var name: String?
    public var entryDate: DayKey?
    public var startedAt: String?
    public var endedAt: String?
    public var completedAt: String?
    /// La durée corrigée à la main (`manualDurationSec`) voyage dans le brouillon.
    public var draftState: JSONValue?
    public var notes: String?
    public var sourceRoutineId: String?
    public var sourceRoutineDayId: String?
    public var energy: WorkoutEnergy?
    public var exercises: [Exercise]
    public var clientMutationId: String?

    public init(localSessionId: String, sessionId: String? = nil, name: String? = nil, entryDate: DayKey? = nil,
                startedAt: String? = nil, endedAt: String? = nil, completedAt: String? = nil,
                draftState: JSONValue? = nil, notes: String? = nil,
                sourceRoutineId: String? = nil, sourceRoutineDayId: String? = nil, energy: WorkoutEnergy? = nil,
                exercises: [Exercise], clientMutationId: String? = nil) {
        self.localSessionId = localSessionId
        self.sessionId = sessionId
        self.name = name
        self.entryDate = entryDate
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.completedAt = completedAt
        self.draftState = draftState
        self.notes = notes
        self.sourceRoutineId = sourceRoutineId
        self.sourceRoutineDayId = sourceRoutineDayId
        self.energy = energy
        self.exercises = exercises
        self.clientMutationId = clientMutationId
    }

    private enum CodingKeys: String, CodingKey {
        case localSessionId, sessionId, name, entryDate, startedAt, endedAt, completedAt, draftState, notes,
             sourceRoutineId, sourceRoutineDayId, energy, exercises, clientMutationId
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(localSessionId, forKey: .localSessionId)
        try c.encode(sessionId, forKey: .sessionId) // null explicite
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(entryDate, forKey: .entryDate)
        try c.encodeIfPresent(startedAt, forKey: .startedAt)
        try c.encodeIfPresent(endedAt, forKey: .endedAt)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        try c.encodeIfPresent(draftState, forKey: .draftState)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(sourceRoutineId, forKey: .sourceRoutineId)
        try c.encodeIfPresent(sourceRoutineDayId, forKey: .sourceRoutineDayId)
        try c.encodeIfPresent(energy, forKey: .energy)
        try c.encode(exercises, forKey: .exercises)
        try c.encodeIfPresent(clientMutationId, forKey: .clientMutationId)
    }
}
