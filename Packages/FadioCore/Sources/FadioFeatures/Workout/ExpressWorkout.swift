import Foundation

// Séance express, remplacement d'exercice et estimation de durée (refonte, lot 3). Logique pure.

/// Un exercice prévu pour une séance construite sur l'iPhone (séance express, séance à deux).
public struct LivePlanItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var exerciseId: String
    public var name: String
    public var sets: Int
    public var repMin: Int?
    public var repMax: Int?
    public var restSec: Double?
    public var supersetGroup: String?
    public var id: String { exerciseId + (supersetGroup ?? "") }

    public init(exerciseId: String, name: String, sets: Int, repMin: Int? = nil, repMax: Int? = nil,
                restSec: Double? = nil, supersetGroup: String? = nil) {
        self.exerciseId = exerciseId
        self.name = name
        self.sets = sets
        self.repMin = repMin
        self.repMax = repMax
        self.restSec = restSec
        self.supersetGroup = supersetGroup
    }

    public var target: SetTarget { SetTarget(sets: sets, repRangeMin: repMin, repRangeMax: repMax) }
}

/// Les durées proposées pour une séance express (minutes).
public enum ExpressDuration: Int, CaseIterable, Hashable, Sendable {
    case short = 15
    case medium = 25
    case long = 35

    /// Exercices gardés tels quels, avant le superset de fin.
    var mainCount: Int {
        switch self {
        case .short: return 1
        case .medium: return 2
        case .long: return 4
        }
    }

    /// Les séances courtes finissent par un superset des deux exercices suivants.
    var endsWithSuperset: Bool { self != .long }

    var setCap: Int { self == .long ? 4 : 3 }
}

/// La séance express : l'essentiel d'un jour de programme dans le temps disponible.
public enum ExpressWorkout {
    /// Repos raccourci (secondes).
    public static let restCap: Double = 75
    public static let supersetGroup = "express-ss"

    /// - Parameters:
    ///   - day: le jour de programme d'origine.
    ///   - duration: le temps disponible.
    ///   - crowdedGym: « salle pleine » : la barre est remplacée par des haltères ou une machine.
    ///   - catalog: le catalogue, pour trouver les remplaçants.
    public static func plan(from day: RoutineDay, duration: ExpressDuration, crowdedGym: Bool = false, catalog: [Exercise] = []) -> [LivePlanItem] {
        let source = day.sortedExercises.filter { $0.exerciseId != nil }
        var result: [LivePlanItem] = []
        for (index, item) in source.enumerated() {
            let isMain = index < duration.mainCount
            let isSuperset = !isMain && duration.endsWithSuperset && index < duration.mainCount + 2
            guard isMain || isSuperset else { continue }
            guard let exerciseId = item.exerciseId else { continue }
            var id = exerciseId
            var name = item.displayName ?? ""
            if crowdedGym, let original = item.exercise ?? catalog.first(where: { $0.id == exerciseId }),
               original.equipment?.lowercased() == "barbell",
               let replacement = ExerciseAlternatives.list(for: original, in: catalog, avoiding: ["barbell"]).first {
                id = replacement.id
                name = replacement.displayName ?? name
            }
            let sets = min(max(item.targetSets ?? 3, 1), duration.setCap)
            let rest = min(item.restSecDefault ?? restCap, restCap)
            result.append(LivePlanItem(exerciseId: id, name: name, sets: sets, repMin: item.repRangeMin, repMax: item.repRangeMax,
                                       restSec: rest, supersetGroup: isSuperset ? supersetGroup : nil))
        }
        // Un superset d'un seul exercice n'en est pas un.
        if result.filter({ $0.supersetGroup != nil }).count == 1, let lone = result.firstIndex(where: { $0.supersetGroup != nil }) {
            result[lone].supersetGroup = nil
        }
        return result
    }

    /// Durée estimée en minutes (45 s par série, plus le repos ; un tour de superset n'a qu'un repos).
    public static func estimatedMinutes(_ items: [LivePlanItem], defaultRest: Double = LiveWorkoutAssumptions.defaultRestSec) -> Int {
        var seconds: Double = 0
        var countedGroups = Set<String>()
        for item in items {
            let rest = item.restSec ?? defaultRest
            seconds += Double(item.sets) * 45
            if let group = item.supersetGroup {
                if !countedGroups.contains(group) {
                    countedGroups.insert(group)
                    seconds += Double(item.sets) * rest
                }
            } else {
                seconds += Double(item.sets) * rest
            }
        }
        return Int((seconds / 60).rounded())
    }

    /// Le plan d'un jour de programme tel quel (séance à deux, aperçu).
    public static func plan(from day: RoutineDay) -> [LivePlanItem] {
        day.sortedExercises.compactMap { item in
            guard let id = item.exerciseId else { return nil }
            return LivePlanItem(exerciseId: id, name: item.displayName ?? "", sets: max(item.targetSets ?? 3, 1),
                                repMin: item.repRangeMin, repMax: item.repRangeMax, restSec: item.restSecDefault,
                                supersetGroup: item.supersetGroup)
        }
    }

    /// Séries au total d'un plan.
    public static func totalSets(_ items: [LivePlanItem]) -> Int { items.reduce(0) { $0 + $1.sets } }
}

/// Les exercices qui peuvent en remplacer un autre : mêmes muscles principaux.
public enum ExerciseAlternatives {
    /// Du plus proche au plus éloigné : même muscle principal, puis le plus de muscles secondaires
    /// en commun, puis même catégorie. `avoiding` écarte un matériel (« salle pleine »).
    public static func list(for exercise: Exercise, in catalog: [Exercise], avoiding equipment: Set<String> = [], limit: Int = 8) -> [Exercise] {
        let primary = Set(muscles(exercise).primary)
        guard !primary.isEmpty else { return [] }
        let secondary = Set(muscles(exercise).secondary)
        let avoided = Set(equipment.map { $0.lowercased() })
        let candidates = catalog.filter { other in
            guard other.id != exercise.id, !other.isArchived else { return false }
            if let kit = other.equipment?.lowercased(), avoided.contains(kit) { return false }
            return !primary.isDisjoint(with: muscles(other).primary)
        }
        func score(_ other: Exercise) -> Int {
            var value = secondary.intersection(muscles(other).secondary).count * 2
            if other.category == exercise.category { value += 1 }
            if other.isCustom != true { value += 1 }
            return value
        }
        let sorted = candidates.sorted { lhs, rhs in
            let l = score(lhs), r = score(rhs)
            if l != r { return l > r }
            return (lhs.displayName ?? "").localizedCaseInsensitiveCompare(rhs.displayName ?? "") == .orderedAscending
        }
        return Array(sorted.prefix(max(0, limit)))
    }

    /// Muscles principaux et secondaires d'un exercice (en minuscules, sans doublon).
    public static func muscles(_ exercise: Exercise) -> (primary: [String], secondary: [String]) {
        var primary: [String] = []
        for muscle in [exercise.primaryMuscle].compactMap({ $0 }) + (exercise.primaryMuscles ?? []) {
            let key = muscle.lowercased()
            if !key.isEmpty && !primary.contains(key) { primary.append(key) }
        }
        var secondary: [String] = []
        for muscle in exercise.secondaryMuscles ?? [] {
            let key = muscle.lowercased()
            if !key.isEmpty && !primary.contains(key) && !secondary.contains(key) { secondary.append(key) }
        }
        return (primary, secondary)
    }
}

/// Durée d'un jour de programme, pour l'annoncer (« environ 52 min »).
public enum RoutineEstimate {
    public static func minutes(_ day: RoutineDay, defaultRest: Double = LiveWorkoutAssumptions.defaultRestSec) -> Int {
        ExpressWorkout.estimatedMinutes(ExpressWorkout.plan(from: day), defaultRest: defaultRest)
    }

    public static func totalSets(_ day: RoutineDay) -> Int {
        ExpressWorkout.totalSets(ExpressWorkout.plan(from: day))
    }
}
