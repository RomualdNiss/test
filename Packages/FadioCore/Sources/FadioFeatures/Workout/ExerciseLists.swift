import Foundation

/// Ce que l'utilisateur fait vraiment, lu dans ses séances terminées.
public struct ExerciseUsage: Equatable, Sendable {
    /// Les exercices, du dernier fait au plus ancien.
    public private(set) var recent: [String] = []
    /// Le nombre de séances où chaque exercice apparaît.
    public private(set) var counts: [String: Int] = [:]

    public init() {}

    /// `sessions` : une liste d'exercices par séance, de la plus récente à la plus ancienne.
    public init(sessions: [[String]]) {
        for session in sessions {
            var seen: Set<String> = []
            // Un exercice repris deux fois dans la même séance ne compte qu'une fois.
            for id in session where seen.insert(id).inserted {
                if counts[id] == nil { recent.append(id) }
                counts[id, default: 0] += 1
            }
        }
    }

    /// Tous les exercices déjà faits, dans l'ordre voulu. `picked` : ceux choisis à l'instant, le dernier d'abord ;
    /// ils comptent comme une séance de plus.
    public func sorted(by sort: ExerciseHabitSort, picked: [String] = []) -> [String] {
        let latest = picked + recent.filter { !picked.contains($0) }
        guard sort == .frequent else { return latest }
        let ranked: [(id: String, count: Int, rank: Int)] = latest.enumerated().map { entry in
            let id = entry.element
            return (id: id, count: (counts[id] ?? 0) + (picked.contains(id) ? 1 : 0), rank: entry.offset)
        }
        // À égalité, le plus récent.
        return ranked
            .sorted { a, b in a.count == b.count ? a.rank < b.rank : a.count > b.count }
            .map { $0.id }
    }
}

/// L'ordre de « Mes exercices ».
public enum ExerciseHabitSort: String, CaseIterable, Sendable {
    /// Le dernier fait d'abord.
    case recent
    /// Le plus fait d'abord.
    case frequent
}

/// Un mois d'historique à lire. Un mois passé ne change presque plus : on garde sa réponse au lieu de la redemander.
struct ExerciseUsageMonth: Sendable {
    let query: WorkoutSessionQuery
    /// Une réponse lue après cette date est complète, séances envoyées en retard comprises.
    let settledAt: Date

    /// Deux ans, du mois en cours au plus ancien.
    static let count = 24
    /// Après six mois sans séance, on considère qu'il n'y a rien avant.
    static let emptyBeforeStopping = 6

    static func all(today: DayKey, startOfDay: (DayKey) -> Date) -> [ExerciseUsageMonth] {
        var months: [ExerciseUsageMonth] = []
        var first = today.adding(days: 1 - today.day)
        var end = today
        // La fin du mois en cours, pour que sa requête reste la même d'un jour à l'autre.
        while end.adding(days: 1).month == today.month { end = end.adding(days: 1) }
        for _ in 0..<count {
            let query = WorkoutSessionQuery(view: .full, status: .completed, from: first, to: end, limit: WorkoutSessionQuery.maximumLimit)
            months.append(ExerciseUsageMonth(query: query, settledAt: startOfDay(end.adding(days: 8))))
            end = first.adding(days: -1)
            first = end.adding(days: 1 - end.day)
        }
        return months
    }
}

/// Les séances lues pour `ExerciseUsage` : seulement les identifiants, le reste de la réponse est ignoré.
struct ExerciseUsagePage: Decodable, Sendable {
    struct Session: Decodable, Sendable {
        var exercises: [Item]?
    }

    struct Item: Decodable, Sendable {
        var exerciseId: String?
        var orderIndex: Int?
    }

    var sessions: [Session]

    /// Les exercices de chaque séance. Le serveur rend déjà les séances les plus récentes d'abord.
    var exerciseIDs: [[String]] {
        sessions.map { session in
            WorkoutOrdering.sorted(session.exercises ?? [], by: \.orderIndex).compactMap(\.exerciseId)
        }
    }
}

/// Les exercices de base, par groupe musculaire : les grands classiques d'une salle, dans l'ordre où l'on y pense.
/// Ce sont des clés du catalogue ; `FadioTests` vérifie que chacune existe.
public enum ExerciseBasics: String, CaseIterable, Sendable {
    case chest, back, shoulders, legs, arms, core, cardio

    public var keys: [String] {
        switch self {
        case .chest:
            return ["gv-0025", "dumbbell_bench_press", "gv-0047", "gv-0314", "push_up", "gv-0251", "butterfly_pec_deck",
                    "cable_fly_crossovers", "incline_chest_press_machine", "iso_lateral_chest_press_machine"]
        case .back:
            return ["pull_up", "chin_up", "gv-0017", "lat_pulldown_cable", "lat_pulldown_close_grip_cable", "gv-0861", "gv-0027",
                    "gv-0293", "chest_supported_t_bar_row", "gv-0032", "face_pull"]
        case .shoulders:
            return ["overhead_press_barbell", "seated_overhead_press_dumbbell", "seated_shoulder_press_machine", "gv-0334",
                    "lateral_raise_machine", "rear_delt_reverse_fly_machine", "chest_supported_reverse_fly_dumbbell", "gv-0406"]
        case .legs:
            return ["squat_barbell", "leg_press_machine", "hack_squat_machine", "leg_extension_machine", "gv-0586",
                    "seated_leg_curl_machine", "gv-0085", "hip_thrust", "lunges", "bulgarian_split_squat",
                    "standing_calf_raise_machine", "seated_calf_raise", "gv-0597", "gv-0598"]
        case .arms:
            return ["bicep_curl_barbell", "bicep_curl_dumbbell", "gv-0313", "bicep_curl_cable", "preacher_curl_machine",
                    "triceps_rope_pushdown", "triceps_extension_cable", "gv-0060", "gv-0814", "bench_dip"]
        case .core:
            return ["plank", "side_plank", "gv-0274", "crunch_machine", "gv-0472", "ab_wheel", "russian_twist", "mountain_climber"]
        case .cardio:
            return ["warm_up", "treadmill", "running_2", "walking_2", "cycling_2", "elliptical", "rowing_machine",
                    "stair_machine", "jump_rope_2", "swimming", "stretching"]
        }
    }
}

/// Une liste du catalogue, à faire défiler sans rien taper.
public struct ExerciseList: Identifiable, Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// « Mes exercices » : tous ceux déjà faits, par récence ou par fréquence.
        case mine
        case basics(ExerciseBasics)
        case all
        /// Les résultats d'une recherche, les meilleurs d'abord.
        case results
    }

    public let kind: Kind
    public let exercises: [Exercise]

    public var id: Kind { kind }

    public init(kind: Kind, exercises: [Exercise]) {
        self.kind = kind
        self.exercises = exercises
    }

    /// Mes exercices, exercices de base, puis tout le catalogue. `exercises` est déjà filtré et trié :
    /// une liste que les filtres vident disparaît.
    static func browse(_ exercises: [Exercise], mine: [String]) -> [ExerciseList] {
        guard !exercises.isEmpty else { return [] }
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let keyed: [(String, Exercise)] = exercises.compactMap { exercise in exercise.key.map { ($0, exercise) } }
        let byKey = Dictionary(keyed, uniquingKeysWith: { first, _ in first })

        var lists: [ExerciseList] = []
        lists.append(ExerciseList(kind: .mine, exercises: mine.compactMap { byID[$0] }))
        for group in ExerciseBasics.allCases {
            lists.append(ExerciseList(kind: .basics(group), exercises: group.keys.compactMap { byKey[$0] }))
        }
        lists.append(ExerciseList(kind: .all, exercises: exercises))
        return lists.filter { !$0.exercises.isEmpty }
    }
}
