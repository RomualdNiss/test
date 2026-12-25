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
    /// Effort ressenti sur 10, envoyé avec la série (facultatif pour relire les séances gardées avant ce champ).
    public var rpe: Double?

    // Un tour de cardio (ou un gainage : la durée seule). Facultatifs, eux aussi.
    public var durationSec: Double?
    public var distanceKm: Double?
    public var inclinePct: Double?
    public var elevationGainM: Double?
    public var avgHr: Double?
    public var maxHr: Double?
    /// L'objectif de temps choisi avant de démarrer (reste sur l'iPhone).
    public var goalSec: Double?

    public init(id: String = LiveSet.plannedID(), weightKg: Double? = nil, reps: Int? = nil, setType: WorkoutSetType = .normal,
                completed: Bool = false, completedAt: Date? = nil, isPersisted: Bool = false, rpe: Double? = nil,
                durationSec: Double? = nil, distanceKm: Double? = nil, inclinePct: Double? = nil, elevationGainM: Double? = nil,
                avgHr: Double? = nil, maxHr: Double? = nil, goalSec: Double? = nil) {
        self.rpe = rpe
        self.durationSec = durationSec
        self.distanceKm = distanceKm
        self.inclinePct = inclinePct
        self.elevationGainM = elevationGainM
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.goalSec = goalSec
        self.id = id
        self.weightKg = weightKg
        self.reps = reps
        self.setType = setType
        self.completed = completed
        self.completedAt = completedAt
        self.isPersisted = isPersisted
    }

    public static func plannedID() -> String { "plan-" + UUID().uuidString.lowercased() }

    /// L'allure du tour, en secondes par kilomètre.
    public var paceSecPerKm: Double? {
        guard let durationSec, durationSec > 0, let distanceKm, distanceKm > 0 else { return nil }
        return durationSec / distanceKm
    }

    /// La vitesse du tour, en km/h.
    public var speedKmh: Double? { paceSecPerKm.map { 3_600 / $0 } }

    /// La pente du tour : celle saisie, sinon déduite du dénivelé et de la distance.
    public var slopePct: Double? {
        if let inclinePct, inclinePct > 0 { return inclinePct }
        guard let elevationGainM, elevationGainM > 0, let distanceKm, distanceKm > 0 else { return nil }
        return min(40, elevationGainM / distanceKm / 10)
    }
}

/// Ce que le catalogue dit d'un exercice, gardé avec la séance : muscles et calories se calculent hors ligne.
public struct LiveExerciseInfo: Codable, Equatable, Sendable {
    public var key: String?
    public var name: String?
    public var category: String?
    public var equipment: String?
    public var defaultUnit: String?
    public var primaryMuscles: [String]
    public var secondaryMuscles: [String]
    public var target: String?
    public var bodyPart: String?
    public var isCompound: Bool?
    /// Le type de saisie choisi par l'utilisateur ; il passe avant le catalogue.
    public var unitChoice: String?

    public init(key: String? = nil, name: String? = nil, category: String? = nil, equipment: String? = nil, defaultUnit: String? = nil,
                primaryMuscles: [String] = [], secondaryMuscles: [String] = [], target: String? = nil, bodyPart: String? = nil,
                isCompound: Bool? = nil) {
        self.key = key
        self.name = name
        self.category = category
        self.equipment = equipment
        self.defaultUnit = defaultUnit
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.target = target
        self.bodyPart = bodyPart
        self.isCompound = isCompound
    }

    public init(_ exercise: Exercise) {
        self.init(key: exercise.key, name: exercise.name, category: exercise.category, equipment: exercise.equipment,
                  defaultUnit: exercise.defaultUnit,
                  primaryMuscles: exercise.primaryMuscles ?? exercise.primaryMuscle.map { [$0] } ?? [],
                  secondaryMuscles: exercise.secondaryMuscles ?? [], target: exercise.target, bodyPart: exercise.bodyPart,
                  isCompound: exercise.isCompound)
        unitChoice = exercise.unitChoice
    }
}

/// Ce qu'on saisit pour un exercice.
public enum LiveExerciseKind: Hashable, Sendable {
    /// Poids et répétitions.
    case strength
    /// Durée et distance, un tour à la fois (course, vélo, sport).
    case cardio
    /// Une durée seule, répétée en séries (gainage).
    case hold

    /// Même règle que la webapp (`exerciseMode`), le gainage à part.
    public init(info: LiveExerciseInfo?) {
        let category = info?.category?.lowercased() ?? ""
        let unit = info?.defaultUnit?.lowercased() ?? ""
        let isActivity = category == "cardio" || category == "sport"
        // Le choix de l'utilisateur d'abord : il a corrigé le type parce que le catalogue se trompait.
        switch info?.unitChoice.flatMap(ExerciseUnitChoice.init(rawValue:)) {
        case .reps: self = .strength; return
        case .distance: self = .cardio; return
        case .duration: self = isActivity ? .cardio : .hold; return
        case nil: break
        }
        if isActivity || unit == "distance" {
            self = .cardio
        } else if ["duration", "time", "sec"].contains(unit) || (category == "mobility" && ["", "mixed"].contains(unit)) {
            // Un échauffement ou un étirement sans type précis se compte en temps.
            self = .hold
        } else {
            self = .strength
        }
    }

    /// Ce choix, tel que le serveur l'enregistre.
    public var unitChoice: ExerciseUnitChoice {
        switch self {
        case .strength: return .reps
        case .hold: return .duration
        case .cardio: return .distance
        }
    }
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
    /// Toutes les séries de cette fois-là, dans l'ordre (échauffements exclus).
    public var sets: [LivePreviousSet]?
    /// La charge ne monte plus, ou il est temps d'y revenir : lu après le reste (facultatif pour relire les séances gardées avant ce champ).
    public var trend: LoadTrend?

    public init(weightKg: Double? = nil, reps: Int? = nil, day: DayKey? = nil, sets: [LivePreviousSet]? = nil) {
        self.weightKg = weightKg
        self.reps = reps
        self.day = day
        self.sets = sets
    }

    /// La même série la dernière fois ; à défaut, la meilleure.
    public func set(at index: Int) -> LivePreviousSet? {
        if let sets, sets.indices.contains(index) { return sets[index] }
        if let sets, let last = sets.last { return last }
        guard weightKg != nil || reps != nil else { return nil }
        return LivePreviousSet(weightKg: weightKg, reps: reps)
    }

    /// Le cardio de la dernière fois : durée et distance réunies.
    public var cardio: LivePreviousSet? {
        guard let sets else { return nil }
        let duration = sets.compactMap(\.durationSec).reduce(0, +)
        let distance = sets.compactMap(\.distanceKm).reduce(0, +)
        guard duration > 0 else { return nil }
        return LivePreviousSet(durationSec: duration, distanceKm: distance > 0 ? distance : nil)
    }
}

/// Une série de la dernière fois.
public struct LivePreviousSet: Codable, Equatable, Sendable {
    public var weightKg: Double?
    public var reps: Int?
    public var durationSec: Double?
    public var distanceKm: Double?

    public init(weightKg: Double? = nil, reps: Int? = nil, durationSec: Double? = nil, distanceKm: Double? = nil) {
        self.weightKg = weightKg
        self.reps = reps
        self.durationSec = durationSec
        self.distanceKm = distanceKm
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
    /// La fiche du catalogue (facultatif pour relire les séances gardées avant ce champ).
    public var info: LiveExerciseInfo?

    public init(id: String, exerciseId: String, name: String, restSec: Double? = nil, supersetGroup: String? = nil,
                target: LiveTarget? = nil, previous: LivePrevious? = nil, notes: String? = nil, sets: [LiveSet] = [],
                info: LiveExerciseInfo? = nil) {
        self.info = info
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
    public var kind: LiveExerciseKind { LiveExerciseKind(info: info) }
    public var isCardio: Bool { kind == .cardio }
}

/// Le repos en cours.
public struct RestTimer: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var endsAt: Date
    /// La durée qui remplit l'anneau. Elle ne suit pas « −15 » et ne grandit que si le temps restant la dépasse
    /// (facultatif pour relire les séances gardées avant ce champ).
    public var totalSec: TimeInterval?

    public init(startedAt: Date, endsAt: Date, totalSec: TimeInterval? = nil) {
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.totalSec = totalSec
    }

    public var duration: TimeInterval { endsAt.timeIntervalSince(startedAt) }
    /// La durée de départ de ce repos.
    public var total: TimeInterval { totalSec ?? duration }

    public func remaining(at now: Date) -> TimeInterval { max(0, endsAt.timeIntervalSince(now)) }

    public func isOver(at now: Date) -> Bool { now >= endsAt }

    /// La part de l'anneau encore pleine, de 1 à 0.
    public func fraction(at now: Date) -> Double {
        total > 0 ? min(1, max(0, remaining(at: now) / total)) : 0
    }

    /// Allonge (ou raccourcit) le repos, sans le faire finir avant maintenant.
    public func adjusted(by seconds: TimeInterval, now: Date) -> RestTimer {
        let end = max(now, endsAt.addingTimeInterval(seconds))
        return RestTimer(startedAt: startedAt, endsAt: end, totalSec: max(total, end.timeIntervalSince(now)))
    }
}

/// Le chrono d'un tour de cardio. Il se calcule depuis l'heure de départ : il survit à la fermeture de l'app.
public struct CardioTimer: Codable, Equatable, Sendable {
    public var exerciseID: String
    public var setID: String
    /// Le départ, reculé du temps déjà fait quand on continue un tour arrêté.
    public var startedAt: Date
    public var pausedAt: Date?
    public var pausedTotal: TimeInterval
    /// L'objectif de temps ; le chrono continue après l'avoir atteint.
    public var goalSec: Double?

    public init(exerciseID: String, setID: String, startedAt: Date, pausedAt: Date? = nil, pausedTotal: TimeInterval = 0, goalSec: Double? = nil) {
        self.exerciseID = exerciseID
        self.setID = setID
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.pausedTotal = pausedTotal
        self.goalSec = goalSec
    }

    public var isPaused: Bool { pausedAt != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        max(0, (pausedAt ?? now).timeIntervalSince(startedAt) - pausedTotal)
    }

    /// Le départ décalé des pauses : « maintenant − départ » donne le temps du tour. Nil en pause.
    public var clockStart: Date? { isPaused ? nil : startedAt.addingTimeInterval(pausedTotal) }

    /// Quand l'objectif sera (ou a été) atteint ; nil sans objectif ou en pause.
    public var goalDate: Date? {
        guard let goalSec, goalSec > 0, let clockStart else { return nil }
        return clockStart.addingTimeInterval(goalSec)
    }

    public func goalReached(at now: Date) -> Bool {
        guard let goalSec, goalSec > 0 else { return false }
        return elapsed(at: now) >= goalSec
    }

    /// L'avancement vers l'objectif (0 sans objectif).
    public func fraction(at now: Date) -> Double {
        guard let goalSec, goalSec > 0 else { return 0 }
        return min(1, elapsed(at: now) / goalSec)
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
    /// Les notes de la séance, pour soi.
    public var notes: String?
    /// Le chrono du tour de cardio en cours.
    public var cardio: CardioTimer?
    /// Le brouillon lu sur le serveur, à fusionner quand on corrige la durée.
    public var draftState: JSONValue?

    public init(sessionId: String, name: String?, day: DayKey, startedAt: Date, pausedAt: Date? = nil, pausedTotal: TimeInterval = 0,
                sourceRoutineId: String? = nil, sourceRoutineDayId: String? = nil, exercises: [LiveExercise] = [],
                currentExerciseID: String? = nil, rest: RestTimer? = nil, needsRoutineReconcile: Bool = false,
                wasPlanned: Bool? = nil, notes: String? = nil, cardio: CardioTimer? = nil, draftState: JSONValue? = nil) {
        self.notes = notes
        self.cardio = cardio
        self.draftState = draftState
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

    /// Le temps des tours chronométrés déjà faits : une séance ne peut pas durer moins.
    public var loggedDurationSec: Double {
        exercises.flatMap(\.sets).filter(\.completed).reduce(0) { $0 + ($1.durationSec ?? 0) }
    }

    /// La distance parcourue dans la séance.
    public var completedDistanceKm: Double {
        exercises.flatMap(\.sets).filter(\.completed).reduce(0) { $0 + ($1.distanceKm ?? 0) }
    }

    public var hasCardio: Bool { exercises.contains { $0.isCardio && $0.completedSets > 0 } }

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
    /// Un cardio se fait d'un bloc : un tour prévu, les autres s'ajoutent.
    public static let cardioPlannedSets = 1
}
