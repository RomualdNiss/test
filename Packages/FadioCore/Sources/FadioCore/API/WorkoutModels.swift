import Foundation

public enum WorkoutStatus: String, Codable, CaseIterable, Sendable {
    case planned
    case inProgress = "in_progress"
    case completed
    case cancelled
}

public enum WorkoutSetType: String, Codable, CaseIterable, Sendable {
    case normal, warmup, drop, failure, amrap
}

/// L'intensité déclarée d'une séance : les quatre crans de la webapp.
public enum WorkoutIntensity: String, Codable, CaseIterable, Sendable {
    case low, moderate, sustained, high

    /// Les anciens noms (`light`, `hard`) restent lisibles.
    public init?(server raw: String) {
        switch raw {
        case "light": self = .low
        case "hard": self = .high
        default: self.init(rawValue: raw)
        }
    }
}

/// D'où viennent les calories d'une séance (le serveur en connaît d'autres : `ai`, `import`, `device`…).
public enum WorkoutEnergySource: String, Codable, Sendable {
    case manual, automatic
}

/// La dépense d'une séance. Sert aussi de corps pour `finish` et `PATCH …/energy`.
public struct WorkoutEnergy: Codable, Equatable, Sendable {
    public var activeCalories: Double?
    public var intensity: String?
    public var source: String?
    /// Les pas faits pendant la séance, pour ne pas compter deux fois la dépense d'une course.
    public var sessionSteps: Double?
    /// Le détail du calcul (la webapp l'affiche tel quel).
    public var details: JSONValue?

    public init(activeCalories: Double? = nil, intensity: WorkoutIntensity? = nil, source: WorkoutEnergySource? = nil,
                sessionSteps: Double? = nil, details: JSONValue? = nil) {
        self.activeCalories = activeCalories
        self.intensity = intensity?.rawValue
        self.source = source?.rawValue
        self.sessionSteps = sessionSteps
        self.details = details
    }

    private enum CodingKeys: String, CodingKey { case activeCalories, intensity, source, sessionSteps, details }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activeCalories = try? c.decodeIfPresent(Double.self, forKey: .activeCalories)
        intensity = try? c.decodeIfPresent(String.self, forKey: .intensity)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        sessionSteps = try? c.decodeIfPresent(Double.self, forKey: .sessionSteps)
        details = try? c.decodeIfPresent(JSONValue.self, forKey: .details)
        // Le serveur range l'intensité dans le détail.
        intensity = intensity ?? details?["intensity"]?.stringValue
    }

    public var intensityValue: WorkoutIntensity? { intensity.flatMap(WorkoutIntensity.init(server:)) }
    public var sourceValue: WorkoutEnergySource? { source.flatMap(WorkoutEnergySource.init(rawValue:)) }
}

/// Une séance : `planned` → `in_progress` → `completed` (ou `cancelled`).
public struct WorkoutSession: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String?
    public var entryDate: String?
    public var status: String?
    public var startedAt: String?
    public var finishedAt: String?
    public var completedAt: String?
    public var durationSec: Double?
    public var notes: String?
    public var sourceRoutineId: String?
    public var sourceRoutineDayId: String?
    public var exerciseCount: Int?
    public var energy: WorkoutEnergy?
    public var exercises: [SessionExercise]?
    /// Le brouillon libre du serveur (`manualDurationSec`…) : un PATCH le remplace en entier, donc on le garde pour le fusionner.
    public var draftState: JSONValue?

    private enum CodingKeys: String, CodingKey {
        case id, name, entryDate, status, startedAt, finishedAt, completedAt, durationSec, notes,
             sourceRoutineId, sourceRoutineDayId, exerciseCount, energy, exercises, draftState
    }

    public init(id: String, name: String? = nil, entryDate: String? = nil, status: WorkoutStatus? = nil,
                exercises: [SessionExercise]? = nil) {
        self.id = id
        self.name = name
        self.entryDate = entryDate
        self.status = status?.rawValue
        self.exercises = exercises
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        entryDate = try? c.decodeIfPresent(String.self, forKey: .entryDate)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        startedAt = try? c.decodeIfPresent(String.self, forKey: .startedAt)
        finishedAt = try? c.decodeIfPresent(String.self, forKey: .finishedAt)
        completedAt = try? c.decodeIfPresent(String.self, forKey: .completedAt)
        // Le serveur donne la durée et la fin sous d'autres noms (`totals.durationSec`, `endedAt`).
        let server = try? decoder.container(keyedBy: LooseKey.self)
        let totals = server?.loose(ServerTotals.self, "totals")
        durationSec = (try? c.decodeIfPresent(Double.self, forKey: .durationSec)) ?? totals?.durationSec.flatMap { $0 > 0 ? $0 : nil }
        finishedAt = finishedAt ?? server?.loose(String.self, "endedAt")
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        sourceRoutineId = (try? c.decodeIfPresent(FlexibleID.self, forKey: .sourceRoutineId))?.rawValue
        sourceRoutineDayId = (try? c.decodeIfPresent(FlexibleID.self, forKey: .sourceRoutineDayId))?.rawValue
        exerciseCount = try? c.decodeIfPresent(Int.self, forKey: .exerciseCount)
        energy = try? c.decodeIfPresent(WorkoutEnergy.self, forKey: .energy)
        draftState = try? c.decodeIfPresent(JSONValue.self, forKey: .draftState)
        exercises = (try? c.decodeIfPresent([WorkoutLenient<SessionExercise>].self, forKey: .exercises))?.compactMap(\.value)
    }

    private struct ServerTotals: Decodable {
        var durationSec: Double?
    }

    public var statusValue: WorkoutStatus? { status.flatMap(WorkoutStatus.init(rawValue:)) }
    public var entryDay: DayKey? { entryDate.flatMap { DayKey(String($0.prefix(10))) } }
    /// Les exercices dans l'ordre de la séance.
    public var sortedExercises: [SessionExercise] { WorkoutOrdering.sorted(exercises ?? [], by: \.orderIndex) }
}

public struct SessionExercise: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var exerciseId: String?
    public var name: String?
    public var orderIndex: Int?
    public var targetSets: Int?
    public var restSecDefault: Double?
    public var supersetGroup: String?
    public var notes: String?
    public var sets: [WorkoutSet]?
    /// La fiche du catalogue, imbriquée par le serveur (catégorie, muscles, matériel).
    public var exercise: Exercise?

    private enum CodingKeys: String, CodingKey {
        case id, exerciseId, name, customName, exercise, orderIndex, targetSets, restSecDefault, supersetGroup, notes, sets
    }

    public init(id: String, exerciseId: String? = nil, name: String? = nil, orderIndex: Int? = nil, targetSets: Int? = nil,
                restSecDefault: Double? = nil, supersetGroup: String? = nil, notes: String? = nil, sets: [WorkoutSet]? = nil) {
        self.id = id
        self.exerciseId = exerciseId
        self.name = name
        self.orderIndex = orderIndex
        self.targetSets = targetSets
        self.restSecDefault = restSecDefault
        self.supersetGroup = supersetGroup
        self.notes = notes
        self.sets = sets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        exerciseId = (try? c.decodeIfPresent(FlexibleID.self, forKey: .exerciseId))?.rawValue
        name = (try? c.decode(String.self, forKey: .customName)) ?? (try? c.decode(String.self, forKey: .name))
        exercise = try? c.decodeIfPresent(Exercise.self, forKey: .exercise)
        if name == nil { name = exercise?.displayName }
        orderIndex = try? c.decodeIfPresent(Int.self, forKey: .orderIndex)
        targetSets = try? c.decodeIfPresent(Int.self, forKey: .targetSets)
        restSecDefault = try? c.decodeIfPresent(Double.self, forKey: .restSecDefault)
        supersetGroup = try? c.decodeIfPresent(String.self, forKey: .supersetGroup)
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        sets = (try? c.decodeIfPresent([WorkoutLenient<WorkoutSet>].self, forKey: .sets))?.compactMap(\.value)
    }

    /// Les séries dans l'ordre.
    public var sortedSets: [WorkoutSet] { WorkoutOrdering.sorted(sets ?? [], by: \.setIndex) }
}

public struct WorkoutSet: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var setIndex: Int?
    public var reps: Int?
    public var weightKg: Double?
    public var rpe: Double?
    public var rir: Double?
    public var restSec: Double?
    public var setType: String?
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

    private enum CodingKeys: String, CodingKey {
        case id, setIndex, reps, weightKg, rpe, rir, restSec, setType, completed, durationSec, distanceKm, tempo, partialReps,
             isWarmup, isDropSet, isFailure, avgHr, maxHr, caloriesBurned, steps, elevationGainM, avgInclinePct, loggedAt
    }

    public init(id: String, setIndex: Int? = nil, reps: Int? = nil, weightKg: Double? = nil, setType: WorkoutSetType? = nil, completed: Bool? = nil,
                durationSec: Double? = nil, distanceKm: Double? = nil, avgHr: Double? = nil) {
        self.durationSec = durationSec
        self.distanceKm = distanceKm
        self.avgHr = avgHr
        self.id = id
        self.setIndex = setIndex
        self.reps = reps
        self.weightKg = weightKg
        self.setType = setType?.rawValue
        self.completed = completed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        setIndex = try? c.decodeIfPresent(Int.self, forKey: .setIndex)
        reps = try? c.decodeIfPresent(Int.self, forKey: .reps)
        weightKg = try? c.decodeIfPresent(Double.self, forKey: .weightKg)
        // L'effort s'écrit `rpe` mais se relit `intensityRpe`.
        rpe = (try? c.decodeIfPresent(Double.self, forKey: .rpe))
            ?? (try? decoder.container(keyedBy: LooseKey.self))?.looseDouble("intensityRpe")
        rir = try? c.decodeIfPresent(Double.self, forKey: .rir)
        restSec = try? c.decodeIfPresent(Double.self, forKey: .restSec)
        setType = try? c.decodeIfPresent(String.self, forKey: .setType)
        completed = try? c.decodeIfPresent(Bool.self, forKey: .completed)
        durationSec = try? c.decodeIfPresent(Double.self, forKey: .durationSec)
        distanceKm = try? c.decodeIfPresent(Double.self, forKey: .distanceKm)
        tempo = try? c.decodeIfPresent(String.self, forKey: .tempo)
        partialReps = try? c.decodeIfPresent(Int.self, forKey: .partialReps)
        isWarmup = try? c.decodeIfPresent(Bool.self, forKey: .isWarmup)
        isDropSet = try? c.decodeIfPresent(Bool.self, forKey: .isDropSet)
        isFailure = try? c.decodeIfPresent(Bool.self, forKey: .isFailure)
        avgHr = try? c.decodeIfPresent(Double.self, forKey: .avgHr)
        maxHr = try? c.decodeIfPresent(Double.self, forKey: .maxHr)
        caloriesBurned = try? c.decodeIfPresent(Double.self, forKey: .caloriesBurned)
        steps = try? c.decodeIfPresent(Double.self, forKey: .steps)
        elevationGainM = try? c.decodeIfPresent(Double.self, forKey: .elevationGainM)
        avgInclinePct = try? c.decodeIfPresent(Double.self, forKey: .avgInclinePct)
        loggedAt = try? c.decodeIfPresent(String.self, forKey: .loggedAt)
    }

    /// Le type de série, en tenant compte des anciens drapeaux (`isWarmup`, `isDropSet`, `isFailure`).
    public var setTypeValue: WorkoutSetType {
        if let type = setType.flatMap(WorkoutSetType.init(rawValue:)) { return type }
        if isWarmup == true { return .warmup }
        if isDropSet == true { return .drop }
        if isFailure == true { return .failure }
        return .normal
    }

    public var isCompleted: Bool { completed == true }
}

/// `GET /workouts/sessions` : une page de séances.
public struct WorkoutSessionPage: Decodable, Equatable, Sendable {
    public var sessions: [WorkoutSession]
    public var hasMore: Bool
    public var nextCursor: String?

    private enum CodingKeys: String, CodingKey { case sessions, hasMore, nextCursor }

    public init(sessions: [WorkoutSession], hasMore: Bool = false, nextCursor: String? = nil) {
        self.sessions = sessions
        self.hasMore = hasMore
        self.nextCursor = nextCursor
    }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self) {
            sessions = ((try? c.decodeIfPresent([WorkoutLenient<WorkoutSession>].self, forKey: .sessions))?.compactMap(\.value)) ?? []
            nextCursor = try? c.decodeIfPresent(String.self, forKey: .nextCursor)
            hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? (nextCursor != nil)
        } else {
            // Ancienne forme : un tableau nu.
            sessions = try workoutDecodeList(WorkoutSession.self, from: decoder, keys: [])
            hasMore = false
            nextCursor = nil
        }
    }
}

/// `{ "session": { … } }` (création, lecture, modification, actions du direct, commit).
public struct WorkoutSessionEnvelope: Decodable, Equatable, Sendable {
    public var session: WorkoutSession?

    private enum CodingKeys: String, CodingKey { case session }

    public init(session: WorkoutSession?) {
        self.session = session
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try? c.decodeIfPresent(WorkoutSession.self, forKey: .session)
    }
}

/// `GET /workouts/sessions/:id/live` : l'état en direct d'une séance.
public struct LiveSessionState: Decodable, Equatable, Sendable {
    public var session: WorkoutSession?
    public var active: Bool?
    public var paused: Bool?
    public var startedAt: String?
    public var elapsedSec: Double?
    /// État libre du direct (appareil actif, exercice courant…) : forme non documentée.
    public var state: JSONValue?
    public var lastEventAt: String?
    public var deviceId: String?

    private enum CodingKeys: String, CodingKey { case live, session, active, paused, startedAt, elapsedSec, state, lastEventAt, deviceId }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: CodingKeys.self)
        // Forme documentée : { live: { … } } ; on accepte aussi l'objet à plat.
        let c = (try? root.nestedContainer(keyedBy: CodingKeys.self, forKey: .live)) ?? root
        session = try? c.decodeIfPresent(WorkoutSession.self, forKey: .session)
        active = try? c.decodeIfPresent(Bool.self, forKey: .active)
        paused = try? c.decodeIfPresent(Bool.self, forKey: .paused)
        startedAt = try? c.decodeIfPresent(String.self, forKey: .startedAt)
        elapsedSec = try? c.decodeIfPresent(Double.self, forKey: .elapsedSec)
        state = try? c.decodeIfPresent(JSONValue.self, forKey: .state)
        lastEventAt = try? c.decodeIfPresent(String.self, forKey: .lastEventAt)
        deviceId = try? c.decodeIfPresent(String.self, forKey: .deviceId)
    }

    public var isActive: Bool { active == true }
    public var isPaused: Bool { paused == true }
}
