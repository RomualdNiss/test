import Foundation

/// Familles d'exercices de l'API.
public enum ExerciseCategory: String, Codable, CaseIterable, Sendable {
    case strength, cardio, mobility, sport, other
}

/// Unités d'un exercice. Liste ouverte : l'API peut en ajouter.
public enum ExerciseUnit: String, Codable, CaseIterable, Sendable {
    case kg, lb, time, distance, reps, bodyweight
}

/// Un exercice du catalogue commun ou un exercice perso.
public struct Exercise: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var key: String?
    public var name: String?
    public var category: String?
    public var primaryMuscle: String?
    public var secondaryMuscles: [String]?
    public var equipment: String?
    public var defaultUnit: String?
    public var isCustom: Bool?
    public var archived: Bool?
    public var archivedAt: String?
    /// Nom personnel choisi par l'utilisateur (étiquette), si l'API le fournit.
    public var label: String?

    public init(id: String, key: String? = nil, name: String? = nil, category: String? = nil, primaryMuscle: String? = nil,
                secondaryMuscles: [String]? = nil, equipment: String? = nil, defaultUnit: String? = nil,
                isCustom: Bool? = nil, archived: Bool? = nil, archivedAt: String? = nil, label: String? = nil) {
        self.id = id
        self.key = key
        self.name = name
        self.category = category
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.defaultUnit = defaultUnit
        self.isCustom = isCustom
        self.archived = archived
        self.archivedAt = archivedAt
        self.label = label
    }

    private enum CodingKeys: String, CodingKey {
        case id, key, name, category, primaryMuscles, isGlobal, isArchived, primaryMuscle, secondaryMuscles, equipment, defaultUnit, isCustom, archived, archivedAt, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id).rawValue
        key = try? c.decodeIfPresent(String.self, forKey: .key)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        category = try? c.decodeIfPresent(String.self, forKey: .category)
        primaryMuscle = try? c.decodeIfPresent(String.self, forKey: .primaryMuscle)
        if primaryMuscle == nil { primaryMuscle = (try? c.decode([String].self, forKey: .primaryMuscles))?.first }
        secondaryMuscles = try? c.decodeIfPresent([String].self, forKey: .secondaryMuscles)
        equipment = try? c.decodeIfPresent(String.self, forKey: .equipment)
        defaultUnit = try? c.decodeIfPresent(String.self, forKey: .defaultUnit)
        isCustom = try? c.decodeIfPresent(Bool.self, forKey: .isCustom)
        archived = try? c.decodeIfPresent(Bool.self, forKey: .archived)
        if isCustom == nil, let global = try? c.decode(Bool.self, forKey: .isGlobal) { isCustom = !global }
        if archived == nil { archived = try? c.decode(Bool.self, forKey: .isArchived) }
        archivedAt = try? c.decodeIfPresent(String.self, forKey: .archivedAt)
        label = try? c.decodeIfPresent(String.self, forKey: .label)
    }

    public var categoryValue: ExerciseCategory? { category.flatMap(ExerciseCategory.init(rawValue:)) }
    public var defaultUnitValue: ExerciseUnit? { defaultUnit.flatMap(ExerciseUnit.init(rawValue:)) }
    public var isArchived: Bool { archived == true || archivedAt != nil }
    /// Le nom à afficher : l'étiquette perso d'abord, puis le nom du catalogue.
    public var displayName: String? { label ?? name }
}

/// `GET /workouts/exercises`
public struct ExerciseCatalogPage: Decodable, Equatable, Sendable {
    public var exercises: [Exercise]

    public init(exercises: [Exercise]) {
        self.exercises = exercises
    }

    public init(from decoder: Decoder) throws {
        exercises = try workoutDecodeList(Exercise.self, from: decoder, keys: ["exercises", "items"])
    }
}

/// `{ "exercise": { … } }` (création ou modification d'un exercice perso).
public struct ExerciseEnvelope: Decodable, Equatable, Sendable {
    public var exercise: Exercise?

    private enum CodingKeys: String, CodingKey { case exercise }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exercise = try? c.decodeIfPresent(Exercise.self, forKey: .exercise)
    }
}

/// Corps de création ou de modification d'un exercice perso.
public struct ExerciseInput: Encodable, Equatable, Sendable {
    public var name: String?
    public var category: ExerciseCategory?
    public var primaryMuscle: String?
    public var secondaryMuscles: [String]?
    public var equipment: String?
    public var defaultUnit: String?
    public var notes: String?

    public init(name: String? = nil, category: ExerciseCategory? = nil, primaryMuscle: String? = nil,
                secondaryMuscles: [String]? = nil, equipment: String? = nil, defaultUnit: String? = nil, notes: String? = nil) {
        self.name = name
        self.category = category
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.defaultUnit = defaultUnit
        self.notes = notes
    }
}

/// `GET /workouts/exercises/:id/adopt` : ce que le remplacement toucherait.
public struct ExerciseAdoptPreview: Decodable, Equatable, Sendable {
    public var sessions: Int?
    public var routines: Int?

    private enum CodingKeys: String, CodingKey { case preview, sessions, routines }

    public init(sessions: Int? = nil, routines: Int? = nil) {
        self.sessions = sessions
        self.routines = routines
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Forme documentée : { preview: { sessions, routines } } ; on accepte aussi la forme à plat.
        let inner = (try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .preview)) ?? c
        sessions = try? inner.decodeIfPresent(Int.self, forKey: .sessions)
        routines = try? inner.decodeIfPresent(Int.self, forKey: .routines)
    }
}

/// Mes préférences par exercice : unités et étiquettes (`GET /exercise-preferences`, `GET /exercise-units`).
///
/// La forme n'est pas documentée : on accepte un dictionnaire `{ exerciseId: valeur }` ou une liste
/// `[{ exerciseId, unit | label }]`, sous `units`/`labels`, ou à la racine pour `/exercise-units`.
public struct ExercisePreferences: Decodable, Equatable, Sendable {
    public var units: [String: String]
    public var labels: [String: String]

    public init(units: [String: String] = [:], labels: [String: String] = [:]) {
        self.units = units
        self.labels = labels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: WorkoutAnyKey.self)
        let unitsKey = WorkoutAnyKey(c.contains(WorkoutAnyKey("overrides")) ? "overrides" : "units"), labelsKey = WorkoutAnyKey("labels")
        if c.contains(unitsKey) || c.contains(labelsKey) || c.contains(WorkoutAnyKey("preferences")) {
            var units = Self.map(c, unitsKey, valueKeys: ["unit", "value"])
            var labels = Self.map(c, labelsKey, valueKeys: ["label", "value"])
            // Liste combinée : { preferences: [{ exerciseId, unit, label }] }
            if let list = try? c.decode([Entry].self, forKey: WorkoutAnyKey("preferences")) {
                for entry in list {
                    if let unit = entry.unit { units[entry.exerciseId] = unit }
                    if let label = entry.label { labels[entry.exerciseId] = label }
                }
            }
            self.units = units
            self.labels = labels
        } else {
            // `/exercise-units` peut rendre directement { exerciseId: unit }.
            units = (try? decoder.singleValueContainer().decode([String: String].self)) ?? [:]
            labels = [:]
        }
    }

    public func unit(for exerciseId: String) -> ExerciseUnit? { units[exerciseId].flatMap(ExerciseUnit.init(rawValue:)) }
    public func label(for exerciseId: String) -> String? { labels[exerciseId] }

    private struct Entry: Decodable {
        let exerciseId: String
        let unit: String?
        let label: String?
        let value: String?

        private enum CodingKeys: String, CodingKey { case exerciseId, unit, label, value }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            exerciseId = try c.decode(FlexibleID.self, forKey: .exerciseId).rawValue
            unit = try? c.decodeIfPresent(String.self, forKey: .unit)
            label = try? c.decodeIfPresent(String.self, forKey: .label)
            value = try? c.decodeIfPresent(String.self, forKey: .value)
        }
    }

    private static func map(_ c: KeyedDecodingContainer<WorkoutAnyKey>, _ key: WorkoutAnyKey, valueKeys: [String]) -> [String: String] {
        guard c.contains(key) else { return [:] }
        if let dict = try? c.decode([String: String].self, forKey: key) { return dict }
        guard let list = try? c.decode([Entry].self, forKey: key) else { return [:] }
        var result: [String: String] = [:]
        for entry in list {
            let value = valueKeys.contains("unit") ? (entry.unit ?? entry.value) : (entry.label ?? entry.value)
            if let value { result[entry.exerciseId] = value }
        }
        return result
    }
}
