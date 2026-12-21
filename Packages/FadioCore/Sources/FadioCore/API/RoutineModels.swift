import Foundation

/// Un programme (routine) : des jours, chacun avec ses exercices et leurs cibles.
public struct Routine: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String?
    public var description: String?
    public var archived: Bool?
    public var archivedAt: String?
    public var days: [RoutineDay]?

    private enum CodingKeys: String, CodingKey { case id, name, description, archived, archivedAt, days }

    public init(id: String, name: String? = nil, description: String? = nil, archived: Bool? = nil, days: [RoutineDay]? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.archived = archived
        self.days = days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        archived = try? c.decodeIfPresent(Bool.self, forKey: .archived)
        archivedAt = try? c.decodeIfPresent(String.self, forKey: .archivedAt)
        days = (try? c.decodeIfPresent([WorkoutLenient<RoutineDay>].self, forKey: .days))?.compactMap(\.value)
    }

    public var isArchived: Bool { archived == true || archivedAt != nil }
    /// Les jours dans l'ordre du programme.
    public var sortedDays: [RoutineDay] { WorkoutOrdering.sorted(days ?? [], by: \.dayIndex) }
}

public struct RoutineDay: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var routineId: String?
    public var name: String?
    public var dayIndex: Int?
    public var exercises: [RoutineExercise]?

    private enum CodingKeys: String, CodingKey { case id, routineId, name, dayIndex, exercises }

    public init(id: String, routineId: String? = nil, name: String? = nil, dayIndex: Int? = nil, exercises: [RoutineExercise]? = nil) {
        self.id = id
        self.routineId = routineId
        self.name = name
        self.dayIndex = dayIndex
        self.exercises = exercises
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        routineId = (try? c.decodeIfPresent(FlexibleID.self, forKey: .routineId))?.rawValue
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        dayIndex = try? c.decodeIfPresent(Int.self, forKey: .dayIndex)
        exercises = (try? c.decodeIfPresent([WorkoutLenient<RoutineExercise>].self, forKey: .exercises))?.compactMap(\.value)
    }

    /// Les exercices dans l'ordre du jour.
    public var sortedExercises: [RoutineExercise] { WorkoutOrdering.sorted(exercises ?? [], by: \.orderIndex) }
}

public struct RoutineExercise: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var exerciseId: String?
    public var name: String?
    public var orderIndex: Int?
    public var targetSets: Int?
    public var repRangeMin: Int?
    public var repRangeMax: Int?
    public var restSecDefault: Double?
    public var supersetGroup: String?
    public var notes: String?
    /// L'exercice du catalogue, si l'API l'imbrique.
    public var exercise: Exercise?

    private enum CodingKeys: String, CodingKey {
        case id, exerciseId, name, customName, orderIndex, targetSets, repRangeMin, repRangeMax, restSecDefault, supersetGroup, notes, exercise
    }

    public init(id: String, exerciseId: String? = nil, name: String? = nil, orderIndex: Int? = nil, targetSets: Int? = nil,
                repRangeMin: Int? = nil, repRangeMax: Int? = nil, restSecDefault: Double? = nil, supersetGroup: String? = nil, notes: String? = nil) {
        self.id = id
        self.exerciseId = exerciseId
        self.name = name
        self.orderIndex = orderIndex
        self.targetSets = targetSets
        self.repRangeMin = repRangeMin
        self.repRangeMax = repRangeMax
        self.restSecDefault = restSecDefault
        self.supersetGroup = supersetGroup
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        exerciseId = (try? c.decodeIfPresent(FlexibleID.self, forKey: .exerciseId))?.rawValue
        name = (try? c.decode(String.self, forKey: .customName)) ?? (try? c.decode(String.self, forKey: .name))
        orderIndex = try? c.decodeIfPresent(Int.self, forKey: .orderIndex)
        targetSets = try? c.decodeIfPresent(Int.self, forKey: .targetSets)
        repRangeMin = try? c.decodeIfPresent(Int.self, forKey: .repRangeMin)
        repRangeMax = try? c.decodeIfPresent(Int.self, forKey: .repRangeMax)
        restSecDefault = try? c.decodeIfPresent(Double.self, forKey: .restSecDefault)
        supersetGroup = try? c.decodeIfPresent(String.self, forKey: .supersetGroup)
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        exercise = try? c.decodeIfPresent(Exercise.self, forKey: .exercise)
    }

    /// Le nom à afficher : celui de l'élément, sinon celui de l'exercice imbriqué.
    public var displayName: String? { name ?? exercise?.displayName }
    /// La cible typée (« 3 × 6–10 » à composer par la vue).
    public var target: SetTarget { SetTarget(sets: targetSets, repRangeMin: repRangeMin, repRangeMax: repRangeMax) }
}

/// `GET /workouts/routines`
public struct RoutineList: Decodable, Equatable, Sendable {
    public var routines: [Routine]

    public init(routines: [Routine]) {
        self.routines = routines
    }

    public init(from decoder: Decoder) throws {
        routines = try workoutDecodeList(Routine.self, from: decoder, keys: ["routines", "items"])
    }
}

/// `{ "routine": { … } }`
public struct RoutineEnvelope: Decodable, Equatable, Sendable {
    public var routine: Routine?

    private enum CodingKeys: String, CodingKey { case routine }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        routine = try? c.decodeIfPresent(Routine.self, forKey: .routine)
    }
}

// MARK: Corps d'écriture

public struct RoutineInput: Encodable, Equatable, Sendable {
    public var name: String?
    public var description: String?
    public var archived: Bool?

    public init(name: String? = nil, description: String? = nil, archived: Bool? = nil) {
        self.name = name
        self.description = description
        self.archived = archived
    }
}

public struct RoutineDayInput: Encodable, Equatable, Sendable {
    public var name: String?
    public var dayIndex: Int?

    public init(name: String? = nil, dayIndex: Int? = nil) {
        self.name = name
        self.dayIndex = dayIndex
    }
}

public struct RoutineExerciseInput: Encodable, Equatable, Sendable {
    public var exerciseId: String?
    public var orderIndex: Int?
    public var targetSets: Int?
    public var repRangeMin: Int?
    public var repRangeMax: Int?
    public var restSecDefault: Double?
    /// `.some(nil)` envoie `null` (retirer du superset) ; `nil` ne touche pas au champ.
    public var supersetGroup: String??
    public var notes: String?

    public init(exerciseId: String? = nil, orderIndex: Int? = nil, targetSets: Int? = nil, repRangeMin: Int? = nil,
                repRangeMax: Int? = nil, restSecDefault: Double? = nil, supersetGroup: String?? = nil, notes: String? = nil) {
        self.exerciseId = exerciseId
        self.orderIndex = orderIndex
        self.targetSets = targetSets
        self.repRangeMin = repRangeMin
        self.repRangeMax = repRangeMax
        self.restSecDefault = restSecDefault
        self.supersetGroup = supersetGroup
        self.notes = notes
    }
}

/// Planifie un programme sur des semaines (`POST /workouts/schedule`).
public struct RoutineScheduleInput: Encodable, Equatable, Sendable {
    public var routineId: String
    public var startDate: DayKey
    /// Jours de la semaine, tels que l'API les attend (la doc montre `[1, 3, 5]`).
    public var weekdays: [Int]
    public var weeks: Int

    public init(routineId: String, startDate: DayKey, weekdays: [Int], weeks: Int) {
        self.routineId = routineId
        self.startDate = startDate
        self.weekdays = weekdays
        self.weeks = weeks
    }
}
