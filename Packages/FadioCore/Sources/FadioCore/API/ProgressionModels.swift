import Foundation

// Progression, records et charge : la doc ne donne que les routes et leurs paramètres.
// Les réponses sont lues de façon tolérante (plusieurs noms de clés, enveloppe ou tableau nu).
// Les valeurs viennent du serveur : l'app ne recalcule ni 1RM, ni volume, ni record.

/// Une séance dans la progression d'un exercice.
public struct ProgressionPoint: Decodable, Equatable, Sendable {
    public var sessionId: String?
    /// Le jour (`YYYY-MM-DD` ou date ISO complète).
    public var date: String?
    public var bestReps: Int?
    public var bestWeightKg: Double?
    /// 1RM estimé, tel que calculé par le serveur.
    public var estimatedOneRepMaxKg: Double?
    public var volumeKg: Double?
    public var setCount: Int?

    public init(sessionId: String? = nil, date: String? = nil, bestReps: Int? = nil, bestWeightKg: Double? = nil,
                estimatedOneRepMaxKg: Double? = nil, volumeKg: Double? = nil, setCount: Int? = nil) {
        self.sessionId = sessionId
        self.date = date
        self.bestReps = bestReps
        self.bestWeightKg = bestWeightKg
        self.estimatedOneRepMaxKg = estimatedOneRepMaxKg
        self.volumeKg = volumeKg
        self.setCount = setCount
    }

    static let oneRepMaxKeys = ["e1rm", "e1RM", "estimated1RM", "estimated1Rm", "estimatedOneRepMax", "oneRepMax", "est1rm", "e1rmKg"]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: WorkoutAnyKey.self)
        sessionId = c.workoutID(["sessionId", "session_id", "id"])
        date = c.workoutFirst(String.self, ["date", "entryDate", "day", "sessionDate", "performedAt", "finishedAt"])
        let best = try? c.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: WorkoutAnyKey("bestSet"))
        bestReps = (best?.workoutNumber(["reps"]) ?? c.workoutNumber(["bestReps", "reps"])).map { Int($0) }
        bestWeightKg = best?.workoutNumber(["weightKg", "weight"]) ?? c.workoutNumber(["bestWeightKg", "weightKg", "maxWeightKg"])
        estimatedOneRepMaxKg = c.workoutNumber(Self.oneRepMaxKeys) ?? best?.workoutNumber(Self.oneRepMaxKeys)
        volumeKg = c.workoutNumber(["volume", "volumeKg", "totalVolume", "totalVolumeKg"])
        setCount = c.workoutNumber(["setCount", "sets", "totalSets"]).map { Int($0) }
    }

    public var day: DayKey? { date.flatMap { DayKey(String($0.prefix(10))) } }
}

/// `GET /workouts/progression/exercises/:id`
public struct ExerciseProgression: Decodable, Equatable, Sendable {
    public var exerciseId: String?
    public var exercise: Exercise?
    /// Du plus ancien au plus récent, comme le serveur les donne.
    public var points: [ProgressionPoint]

    public init(exerciseId: String? = nil, exercise: Exercise? = nil, points: [ProgressionPoint]) {
        self.exerciseId = exerciseId
        self.exercise = exercise
        self.points = points
    }

    static let pointKeys = ["points", "progression", "sessions", "history", "items", "data"]

    public init(from decoder: Decoder) throws {
        guard let root = try? decoder.container(keyedBy: WorkoutAnyKey.self) else {
            points = try workoutDecodeList(ProgressionPoint.self, from: decoder, keys: [])
            return
        }
        // `{ progression: { exercise, points } }` ou l'objet à plat.
        let c = (try? root.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: WorkoutAnyKey("progression"))) ?? root
        exercise = c.workoutFirst(Exercise.self, ["exercise"])
        exerciseId = c.workoutID(["exerciseId"]) ?? exercise?.id
        points = c.workoutList(ProgressionPoint.self, Self.pointKeys) ?? []
    }

    /// Le meilleur 1RM estimé de la période (valeur serveur, pas de calcul).
    public var bestEstimatedOneRepMaxKg: Double? { points.compactMap(\.estimatedOneRepMaxKg).max() }
}

/// Un record personnel.
public struct PersonalRecord: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var exerciseId: String?
    public var exerciseName: String?
    /// Le genre de record (`weight`, `e1rm`, `volume`, `reps`…), brut.
    public var type: String?
    public var value: Double?
    public var reps: Int?
    public var weightKg: Double?
    public var estimatedOneRepMaxKg: Double?
    public var sessionId: String?
    public var achievedAt: String?

    public init(id: String, exerciseId: String? = nil, exerciseName: String? = nil, type: String? = nil, value: Double? = nil,
                reps: Int? = nil, weightKg: Double? = nil, estimatedOneRepMaxKg: Double? = nil, sessionId: String? = nil,
                achievedAt: String? = nil) {
        self.id = id
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.type = type
        self.value = value
        self.reps = reps
        self.weightKg = weightKg
        self.estimatedOneRepMaxKg = estimatedOneRepMaxKg
        self.sessionId = sessionId
        self.achievedAt = achievedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: WorkoutAnyKey.self)
        let exercise = try? c.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: WorkoutAnyKey("exercise"))
        exerciseId = c.workoutID(["exerciseId"]) ?? exercise?.workoutID(["id"])
        exerciseName = c.workoutFirst(String.self, ["exerciseName", "name"]) ?? exercise?.workoutFirst(String.self, ["name"])
        type = c.workoutFirst(String.self, ["type", "kind", "recordType", "metric"])
        value = c.workoutNumber(["value"])
        reps = c.workoutNumber(["reps"]).map { Int($0) }
        weightKg = c.workoutNumber(["weightKg", "weight"])
        estimatedOneRepMaxKg = c.workoutNumber(ProgressionPoint.oneRepMaxKeys)
        sessionId = c.workoutID(["sessionId"])
        achievedAt = c.workoutFirst(String.self, ["achievedAt", "date", "entryDate", "recordedAt", "createdAt"])
        // Sans identifiant, on en fabrique un stable pour les listes SwiftUI.
        id = c.workoutID(["id"])
            ?? [exerciseId ?? "?", type ?? "?", achievedAt ?? "?"].joined(separator: ":")
    }

    public var achievedDay: DayKey? { achievedAt.flatMap { DayKey(String($0.prefix(10))) } }
}

/// `GET /workouts/prs`
public struct PersonalRecordList: Decodable, Equatable, Sendable {
    public var records: [PersonalRecord]

    public init(records: [PersonalRecord]) {
        self.records = records
    }

    public init(from decoder: Decoder) throws {
        records = try workoutDecodeList(PersonalRecord.self, from: decoder, keys: ["prs", "records", "personalRecords", "items"])
    }
}

/// La charge d'un groupe musculaire sur la période.
public struct MuscleLoad: Equatable, Identifiable, Sendable {
    /// Le groupe (clé brute du serveur, ex. `chest`).
    public var muscle: String
    public var sets: Double?
    public var volumeKg: Double?
    public var sessions: Int?

    public var id: String { muscle }

    public init(muscle: String, sets: Double? = nil, volumeKg: Double? = nil, sessions: Int? = nil) {
        self.muscle = muscle
        self.sets = sets
        self.volumeKg = volumeKg
        self.sessions = sessions
    }

    fileprivate init?(muscle fallback: String?, container c: KeyedDecodingContainer<WorkoutAnyKey>) {
        guard let muscle = c.workoutFirst(String.self, ["muscle", "muscleGroup", "group", "key", "name"]) ?? fallback else { return nil }
        self.init(muscle: muscle,
                  sets: c.workoutNumber(["sets", "setCount", "totalSets", "hardSets"]),
                  volumeKg: c.workoutNumber(["volume", "volumeKg", "totalVolume", "load"]),
                  sessions: c.workoutNumber(["sessions", "sessionCount"]).map { Int($0) })
    }
}

/// `GET /workouts/load-summary`
public struct LoadSummary: Decodable, Equatable, Sendable {
    public var from: String?
    public var to: String?
    public var groups: [MuscleLoad]
    public var totalSets: Double?
    public var totalVolumeKg: Double?

    public init(from: String? = nil, to: String? = nil, groups: [MuscleLoad], totalSets: Double? = nil, totalVolumeKg: Double? = nil) {
        self.from = from
        self.to = to
        self.groups = groups
        self.totalSets = totalSets
        self.totalVolumeKg = totalVolumeKg
    }

    static let groupKeys = ["groups", "muscles", "muscleGroups", "byMuscle", "items"]

    public init(from decoder: Decoder) throws {
        guard let root = try? decoder.container(keyedBy: WorkoutAnyKey.self) else {
            groups = Self.groups(fromList: try decoder.unkeyedContainer())
            return
        }
        let c = ["summary", "loadSummary", "load"].lazy
            .compactMap { try? root.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: WorkoutAnyKey($0)) }
            .first ?? root
        from = c.workoutFirst(String.self, ["from", "start", "periodStart"])
        to = c.workoutFirst(String.self, ["to", "end", "periodEnd"])
        totalSets = c.workoutNumber(["totalSets", "sets"])
        totalVolumeKg = c.workoutNumber(["totalVolume", "totalVolumeKg", "volume"])
        groups = []
        for key in Self.groupKeys.map(WorkoutAnyKey.init) where c.contains(key) {
            if let list = try? c.nestedUnkeyedContainer(forKey: key) {
                groups = Self.groups(fromList: list)
                break
            }
            if let dict = try? c.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: key) {
                groups = Self.groups(fromDictionary: dict)
                break
            }
        }
    }

    /// `[{ muscle, sets, volume }]`
    private static func groups(fromList list: UnkeyedDecodingContainer) -> [MuscleLoad] {
        var list = list
        var result: [MuscleLoad] = []
        while !list.isAtEnd {
            if let item = try? list.nestedContainer(keyedBy: WorkoutAnyKey.self) {
                if let load = MuscleLoad(muscle: nil, container: item) { result.append(load) }
            } else {
                _ = try? list.decode(WorkoutSkip.self)
            }
        }
        return result
    }

    /// `{ chest: { sets, volume } }` ou `{ chest: 12 }` (séries).
    private static func groups(fromDictionary dict: KeyedDecodingContainer<WorkoutAnyKey>) -> [MuscleLoad] {
        dict.allKeys.sorted { $0.stringValue < $1.stringValue }.compactMap { key in
            if let item = try? dict.nestedContainer(keyedBy: WorkoutAnyKey.self, forKey: key) {
                return MuscleLoad(muscle: key.stringValue, container: item)
            }
            if let sets = try? dict.decode(Double.self, forKey: key) {
                return MuscleLoad(muscle: key.stringValue, sets: sets)
            }
            return nil
        }
    }
}
