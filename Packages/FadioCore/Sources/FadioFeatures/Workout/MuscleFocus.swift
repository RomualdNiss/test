import Foundation

/// Les groupes musculaires de FitTrack (mêmes clés et mêmes alias que `trainingLoad.js`).
public enum MuscleGroup: String, Codable, CaseIterable, Sendable {
    case chest, back, shoulders, biceps, triceps, forearms, core, quads, hamstrings, glutes, calves, hips, legs, cardio, other

    private static let aliases: [MuscleGroup: [String]] = [
        .chest: ["pectorals", "pecs", "upper_chest", "lower_chest", "serratus_anterior"],
        .back: ["lats", "latissimus_dorsi", "upper_back", "lower_back", "middle_back", "traps", "trapezius", "rhomboids", "spine",
                "erector_spinae", "teres_major", "levator_scapulae"],
        .shoulders: ["delts", "deltoids", "front_delts", "rear_delts", "rear_deltoids", "rear_shoulders", "rotator_cuff"],
        .biceps: ["brachialis"],
        .forearms: ["grip", "grip_muscles", "wrists", "wrist_flexors", "wrist_extensors", "hands"],
        .core: ["abs", "abdominals", "lower_abs", "obliques"],
        .quads: ["quadriceps"],
        .hamstrings: ["hams"],
        .glutes: ["gluteus"],
        .calves: ["soleus", "ankles", "ankle_stabilizers", "feet", "shins"],
        .hips: ["adductors", "abductors", "hip_flexors", "inner_thighs", "groin"],
        .cardio: ["cardiovascular_system"],
    ]

    private static let byAlias: [String: MuscleGroup] = {
        var map: [String: MuscleGroup] = [:]
        for (group, names) in aliases { for name in names { map[name] = group } }
        // Une clé de groupe est toujours son propre alias.
        for group in allCases { map[group.rawValue] = group }
        return map
    }()

    /// Le groupe d'un muscle du catalogue, qui mélange plusieurs vocabulaires (« pectorals », « Upper Chest »…).
    public init(muscle raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "[\\s-]+", with: "_", options: .regularExpression)
        self = Self.byAlias[key] ?? .other
    }
}

/// Un groupe travaillé, avec ses séries.
public struct MuscleShare: Equatable, Identifiable, Sendable {
    public var group: MuscleGroup
    /// Arrondi à la demi-série.
    public var sets: Double
    /// La part du groupe le plus sollicité (1 pour lui) : dose la teinte du mannequin.
    public var intensity: Double

    public var id: String { group.rawValue }
}

/// Ce que la séance a travaillé (portage de `muscleFocus.js`) : un muscle principal compte une série,
/// un muscle qui aide une demi-série. Le cardio ne colorie rien.
public enum MuscleFocus {
    static let secondaryWeight = 0.5

    public struct Item: Equatable, Sendable {
        public var sets: Int
        public var primary: [String]
        public var secondary: [String]

        public init(sets: Int, primary: [String], secondary: [String]) {
            self.sets = sets
            self.primary = primary
            self.secondary = secondary
        }
    }

    public static func shares(_ items: [Item]) -> [MuscleShare] {
        var totals: [MuscleGroup: Double] = [:]
        func add(_ group: MuscleGroup, _ amount: Double) {
            switch group {
            case .cardio, .other: return
            case .legs: for target in [MuscleGroup.quads, .hamstrings, .glutes] { add(target, amount / 3) }
            default: totals[group, default: 0] += amount
            }
        }
        for item in items where item.sets > 0 {
            let primary = Set(item.primary.map(MuscleGroup.init(muscle:)))
            let secondary = Set(item.secondary.map(MuscleGroup.init(muscle:)))
            for group in primary { add(group, Double(item.sets)) }
            // Un muscle listé des deux côtés reste principal.
            for group in secondary where !primary.contains(group) { add(group, Double(item.sets) * secondaryWeight) }
        }
        let rows = totals.filter { $0.value > 0 }.sorted { a, b in
            a.value == b.value ? a.key.rawValue < b.key.rawValue : a.value > b.value
        }
        let top = rows.first?.value ?? 0
        return rows.map { MuscleShare(group: $0.key, sets: ($0.value * 2).rounded() / 2, intensity: top > 0 ? min(1, $0.value / top) : 0) }
    }

    public static func shares(_ state: LiveWorkoutState) -> [MuscleShare] {
        shares(state.exercises.map { Item(sets: $0.completedSets, primary: $0.info?.primaryMuscles ?? [], secondary: $0.info?.secondaryMuscles ?? []) })
    }

    public static func shares(_ session: WorkoutSession) -> [MuscleShare] { shares(items(session)) }

    static func items(_ session: WorkoutSession) -> [Item] {
        session.sortedExercises.map { item in
            let info = item.exercise.map(LiveExerciseInfo.init)
            return Item(sets: (item.sets ?? []).filter { $0.completed != false }.count,
                        primary: info?.primaryMuscles ?? [], secondary: info?.secondaryMuscles ?? [])
        }
    }
}

/// Le nom proposé en terminant une séance libre.
public enum WorkoutNameSuggestion: Equatable, Sendable {
    /// Un ou deux groupes, du plus travaillé au moins travaillé.
    case muscles([MuscleGroup])
    /// Cardio seul : le nom de l'activité.
    case activity(String)

    public static func make(_ state: LiveWorkoutState) -> WorkoutNameSuggestion? {
        let groups = MuscleFocus.shares(state).prefix(2).map(\.group)
        if !groups.isEmpty { return .muscles(Array(groups)) }
        let done = state.exercises.filter { $0.completedSets > 0 && !$0.name.isEmpty }
        return (done.first(where: \.isCardio) ?? done.first).map { .activity($0.name) }
    }
}
