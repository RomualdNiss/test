import Foundation

/// Le tour en cours d'un superset (2 exercices), d'un triset (3) ou d'un circuit : une série de chaque
/// exercice, enchaînées sans repos. L'écran, la Live Activity et les widgets le lisent tel quel.
public struct LiveRound: Equatable, Sendable {
    public enum Progress: Equatable, Sendable {
        case done
        /// La série à faire maintenant.
        case current
        case upcoming
    }

    /// La ligne d'un exercice dans le tour.
    public struct Row: Equatable, Identifiable, Sendable {
        /// L'exercice de la séance.
        public let exercise: LiveExercise
        /// « A », « B », « C »… : la place dans le groupe (stable même si un exercice a moins de séries).
        public let letter: String
        public let set: LiveSet
        public let progress: Progress

        public var id: String { exercise.id }
    }

    /// Le tour (à partir de 1) et leur nombre.
    public let number: Int
    public let total: Int
    /// Le nombre d'exercices du groupe (2 : superset, 3 : triset).
    public let memberCount: Int
    /// Les exercices qui ont une série dans ce tour, dans l'ordre de la séance.
    public let rows: [Row]

    public var current: Row? { rows.first { $0.progress == .current } }

    /// Ce qui s'enchaîne sans repos après la série en cours ; nil si c'est la dernière du tour.
    public var following: Row? {
        guard let place = rows.firstIndex(where: { $0.progress == .current }) else { return nil }
        return (rows[(place + 1)...] + rows[..<place]).first { $0.progress == .upcoming }
    }

    /// Les séries du tour qui restent à faire, celle en cours comprise.
    public var remaining: [Row] {
        guard let current else { return [] }
        return [current] + rows.filter { $0.progress == .upcoming }
    }

    /// « A », « B »… puis un numéro au-delà de Z.
    public static func letter(_ index: Int) -> String {
        guard (0..<26).contains(index), let scalar = Unicode.Scalar(65 + index) else { return String(index + 1) }
        return String(Character(scalar))
    }
}

public extension LiveWorkoutState {
    /// Le tour en cours, si la série à faire appartient à un groupe d'au moins deux exercices.
    var round: LiveRound? {
        guard let position else { return nil }
        let members = supersetMembers(of: position.exerciseIndex)
        guard members.count > 1 else { return nil }
        let rows: [LiveRound.Row] = members.enumerated().compactMap { place, index in
            let exercise = exercises[index]
            guard exercise.sets.indices.contains(position.setIndex) else { return nil }
            let set = exercise.sets[position.setIndex]
            let progress: LiveRound.Progress
            if index == position.exerciseIndex {
                progress = .current
            } else {
                progress = set.completed ? .done : .upcoming
            }
            return LiveRound.Row(exercise: exercise, letter: LiveRound.letter(place), set: set, progress: progress)
        }
        return LiveRound(number: position.setIndex + 1, total: members.map { exercises[$0].sets.count }.max() ?? 0,
                         memberCount: members.count, rows: rows)
    }

    /// La série qui suivra la série en cours.
    var upcoming: (exercise: LiveExercise, set: LiveSet)? {
        guard let position else { return nil }
        var copy = self
        copy.exercises[position.exerciseIndex].sets[position.setIndex].completed = true
        let next = copy.next(afterCompletingIn: position.exerciseIndex, setIndex: position.setIndex)
        guard let id = next.exerciseID, let e = copy.index(ofExercise: id), let s = copy.exercises[e].firstIncompleteIndex else { return nil }
        return (copy.exercises[e], copy.exercises[e].sets[s])
    }

    /// Vrai si l'exercice s'enchaîne avec au moins un autre.
    func isInSuperset(_ exerciseID: String) -> Bool {
        guard let index = index(ofExercise: exerciseID) else { return false }
        return supersetMembers(of: index).count > 1
    }

    /// La lettre de l'exercice dans son groupe ; nil s'il est seul.
    func supersetLetter(of exerciseID: String) -> String? {
        guard let index = index(ofExercise: exerciseID) else { return nil }
        let members = supersetMembers(of: index)
        guard members.count > 1, let place = members.firstIndex(of: index) else { return nil }
        return LiveRound.letter(place)
    }

    /// Le repos réglé après l'exercice, ou après le tour de son groupe. Un groupe n'a qu'un repos :
    /// si ses exercices en portent de différents (programme), c'est le plus long. Nil : repos par défaut.
    func restSec(after exerciseIndex: Int) -> Double? {
        supersetMembers(of: exerciseIndex).compactMap { exercises[$0].restSec }.max()
    }

    /// Le départ du chronomètre, décalé des pauses déjà prises : « maintenant − départ » donne la durée
    /// effective. Nil pendant une pause (le chrono est arrêté).
    var clockStart: Date? {
        isPaused ? nil : startedAt.addingTimeInterval(pausedTotal)
    }

    /// Le tonnage des séries faites (poids × répétitions, échauffements exclus).
    var completedVolumeKg: Double {
        exercises.flatMap(\.sets).filter { $0.completed && $0.setType != .warmup }
            .reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) }
    }
}
