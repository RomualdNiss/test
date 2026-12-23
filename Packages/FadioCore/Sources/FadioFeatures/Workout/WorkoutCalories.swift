import Foundation

// Les calories d'une séance : portage fidèle de `workoutCalories.js` (FitTrack, méthode v7), pour un calcul en direct
// et hors ligne. Mêmes séries → mêmes kcal sur les deux apps : `WorkoutCaloriesTests` compare à des cas produits par le
// JavaScript. Toute modification se fait des DEUX côtés.

/// Une séance vue par le calcul.
public struct CalorieExercise: Equatable, Sendable {
    public var id: String?
    public var name: String?
    /// Le nom libre d'un exercice sans fiche (il compte pour reconnaître une course, un vélo…).
    public var customName: String?
    public var info: LiveExerciseInfo?
    public var restSec: Double?
    public var supersetGroup: String?
    public var orderIndex: Int?
    /// Les séries validées seulement.
    public var sets: [CalorieSet]

    public init(id: String? = nil, name: String? = nil, customName: String? = nil, info: LiveExerciseInfo? = nil, restSec: Double? = nil,
                supersetGroup: String? = nil, orderIndex: Int? = nil, sets: [CalorieSet]) {
        self.id = id
        self.name = name
        self.customName = customName
        self.info = info
        self.restSec = restSec
        self.supersetGroup = supersetGroup
        self.orderIndex = orderIndex
        self.sets = sets
    }

    public static func list(_ state: LiveWorkoutState) -> [CalorieExercise] {
        state.exercises.enumerated().map { index, exercise in
            CalorieExercise(id: exercise.id, name: exercise.name, customName: exercise.info == nil ? exercise.name : nil, info: exercise.info,
                            restSec: exercise.restSec, supersetGroup: exercise.supersetGroup, orderIndex: index,
                            sets: exercise.sets.filter(\.completed).map {
                                CalorieSet(reps: $0.reps, weightKg: $0.weightKg, durationSec: $0.durationSec, distanceKm: $0.distanceKm,
                                           inclinePct: $0.inclinePct, elevationGainM: $0.elevationGainM, avgHr: $0.avgHr, maxHr: $0.maxHr,
                                           rpe: $0.rpe, loggedAt: $0.completedAt)
                            })
        }
    }

    public static func list(_ session: WorkoutSession) -> [CalorieExercise] {
        session.sortedExercises.map { exercise in
            CalorieExercise(id: exercise.id, name: exercise.name, customName: exercise.exercise == nil ? exercise.name : nil,
                            info: exercise.exercise.map(LiveExerciseInfo.init), restSec: exercise.restSecDefault,
                            supersetGroup: exercise.supersetGroup, orderIndex: exercise.orderIndex,
                            sets: exercise.sortedSets.filter { $0.completed != false }.map {
                                CalorieSet(reps: $0.reps, weightKg: $0.weightKg, durationSec: $0.durationSec, distanceKm: $0.distanceKm,
                                           inclinePct: $0.avgInclinePct, elevationGainM: $0.elevationGainM, avgHr: $0.avgHr, maxHr: $0.maxHr,
                                           rpe: $0.rpe, restSec: $0.restSec, loggedAt: WorkoutDates.parse($0.loggedAt))
                            })
        }
    }
}

public struct CalorieSet: Equatable, Sendable {
    public var reps: Int?
    public var weightKg: Double?
    public var durationSec: Double?
    public var distanceKm: Double?
    public var inclinePct: Double?
    public var elevationGainM: Double?
    public var avgHr: Double?
    public var maxHr: Double?
    public var rpe: Double?
    public var restSec: Double?
    /// L'heure de validation : l'écart entre deux séries mesure le repos.
    public var loggedAt: Date?

    public init(reps: Int? = nil, weightKg: Double? = nil, durationSec: Double? = nil, distanceKm: Double? = nil, inclinePct: Double? = nil,
                elevationGainM: Double? = nil, avgHr: Double? = nil, maxHr: Double? = nil, rpe: Double? = nil, restSec: Double? = nil,
                loggedAt: Date? = nil) {
        self.reps = reps
        self.weightKg = weightKg
        self.durationSec = durationSec
        self.distanceKm = distanceKm
        self.inclinePct = inclinePct
        self.elevationGainM = elevationGainM
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.rpe = rpe
        self.restSec = restSec
        self.loggedAt = loggedAt
    }
}

/// Le résultat du calcul. Encodé, c'est le `details` que la webapp enregistre et sait afficher.
public struct WorkoutCalorieEstimate: Encodable, Equatable, Sendable {
    public struct Lap: Encodable, Equatable, Sendable {
        public var effortSec: Double
        public var speedKmh: Double?
        public var inclinePct: Double?
        public var met: Double
        public var kcal: Double
        public var measured: Bool
        public var note: String?
    }

    public struct Sets: Encodable, Equatable, Sendable {
        public var count: Int
        public var reps: Int
        public var workSec: Double
        public var restSec: Double
        public var restSource: String?
    }

    public struct Item: Encodable, Equatable, Identifiable, Sendable {
        public var exerciseId: String?
        public var name: String?
        public var category: String?
        public var supersetGroup: String?
        /// `cardio`, `strength`, `timed` ou `forfait`.
        public var kind: String
        public var effortSec: Double
        public var met: Double?
        public var metScope: String?
        public var kcal: Double
        public var note: String?
        public var laps: [Lap]?
        public var distanceKm: Double?
        public var inclinePct: Double?
        public var sets: Sets?

        public var id: String { exerciseId ?? kind }
    }

    public struct Breakdown: Encodable, Equatable, Sendable {
        public var reps: Int
        public var sets: Int
        public var workSec: Double
        public var restSec: Double
        public var restPerSetSec: Double?
        public var restSource: String?
        public var restMeasuredShare: Double?
        public var densityFactor: Double
        public var muscleFactor: Double
        public var timedSec: Double?
        public var cardioSec: Double
        public var cardioCalories: Double
        public var strengthCalories: Double
        public var forfaitCalories: Double
        public var inclinePct: Double?
        public var spread: Double
        public var notes: [String]
    }

    public var available = true
    public var activeCalories: Double
    public var rangeLow: Double
    public var rangeHigh: Double
    public var intensity: WorkoutIntensity
    public var met: Double
    public var weightKg: Double
    public var durationSec: Double
    public var effortSec: Double
    public var idleSec: Double
    public var methodVersion: String
    public var hasCardio: Bool
    public var items: [Item]
    public var breakdown: Breakdown
}

/// Pourquoi le calcul automatique n'est pas possible.
public enum WorkoutCalorieGap: Error, Equatable, Sendable {
    case missingWeight, missingDuration, missingEffort
}

public enum WorkoutCalories {
    public static let methodVersion = "fittrack-met-2025-v7"

    // MARK: Le calcul

    public static func estimate(_ exercises: [CalorieExercise], weightKg: Double?, durationSec: Double,
                                intensity: WorkoutIntensity) -> Result<WorkoutCalorieEstimate, WorkoutCalorieGap> {
        let weight = weightKg ?? 0
        let duration = max(0, durationSec.rounded())
        guard weight > 0 else { return .failure(.missingWeight) }
        guard duration > 0 else { return .failure(.missingDuration) }

        let perMinPerMet = 3.5 * weight / 200
        let timeline = Timeline(exercises, durationSec: duration)
        let split = Split(timeline, durationSec: duration)
        let entries = timeline.entries
        var notes: [String] = []
        var items: [WorkoutCalorieEstimate.Item] = []
        var cardio = 0.0, strength = 0.0, forfait = 0.0

        if split.forfait {
            let met = strengthMet[intensity]!
            forfait = (met - 1) * perMinPerMet * (split.effortSec / 60)
            items.append(.init(kind: "forfait", effortSec: split.effortSec, met: met, kcal: forfait.rounded(), note: "forfait"))
            notes.append("forfait")
        } else {
            guard split.effortSec > 0 else { return .failure(.missingEffort) }
            let strengthCount = entries.filter { !$0.lap }.count
            let density = densityFactor(strengthCount > 0 ? split.restSec / Double(strengthCount) : 0)
            for (index, exercise) in exercises.enumerated() {
                let mine = entries.filter { $0.exerciseIndex == index }
                guard let first = mine.first else { continue }
                var effort = 0.0, kcal = 0.0, work = 0.0, rest = 0.0, reps = 0
                var note: String?
                var laps: [WorkoutCalorieEstimate.Lap] = []
                var sources: [RestSource] = []
                for entry in mine {
                    if entry.lap {
                        let lap = lapEstimate(exercise, entry.set, category: first.category, intensity: intensity, weightKg: weight)
                        laps.append(lap)
                        effort += lap.effortSec
                        kcal += lap.kcal
                        if note == nil { note = lap.note }
                    } else {
                        let (seconds, burned) = setEstimate(entry, exercise, intensity: intensity, weightKg: weight, density: density)
                        effort += seconds
                        kcal += burned
                        reps += entry.reps
                        work += entry.workSec
                        rest += entry.restSec
                        sources.append(entry.restSource)
                    }
                }
                if let note { notes.append(note) }
                if first.lap { cardio += kcal } else { strength += kcal }
                let minutes = effort / 60
                var item = WorkoutCalorieEstimate.Item(
                    exerciseId: exercise.id, name: displayName(exercise), category: first.category.rawValue,
                    supersetGroup: group(of: exercise),
                    kind: first.lap ? "cardio" : (mine.allSatisfy(\.timed) ? "timed" : "strength"),
                    effortSec: effort.rounded(),
                    met: minutes > 0 ? round1(clamp(kcal / (perMinPerMet * minutes) + 1, 1, maxSustainedMet)) : nil,
                    kcal: kcal.rounded(), note: note)
                if first.lap {
                    item.laps = laps.map { lap in
                        var shown = lap
                        shown.met = round1(lap.met)
                        shown.kcal = lap.kcal.rounded()
                        return shown
                    }
                    let distance = round2(mine.reduce(0) { $0 + max(0, $1.set.distanceKm ?? 0) })
                    item.distanceKm = distance > 0 ? distance : nil
                    let incline = averageIncline(mine.map(\.set))
                    item.inclinePct = incline > 0 ? round2(incline) : nil
                } else {
                    item.sets = .init(count: mine.count, reps: reps, workSec: work.rounded(), restSec: rest.rounded(), restSource: sourceLabel(sources))
                }
                items.append(item)
            }
        }

        // Dans un superset, le MET se lit sur le tour entier.
        var rounds: [String: (kcal: Double, effort: Double, count: Int)] = [:]
        for item in items where item.kind != "cardio" {
            guard let key = item.supersetGroup else { continue }
            let round = rounds[key] ?? (0, 0, 0)
            rounds[key] = (round.kcal + item.kcal, round.effort + item.effortSec, round.count + 1)
        }
        for index in items.indices where items[index].kind != "cardio" {
            guard let key = items[index].supersetGroup, let round = rounds[key], round.count >= 2, round.effort > 0 else { continue }
            items[index].met = round1(clamp(round.kcal / (perMinPerMet * round.effort / 60) + 1, 1, maxSustainedMet))
            items[index].metScope = "superset"
        }

        let total = max(1, (cardio + strength + forfait).rounded())
        let effortMin = split.effortSec / 60
        let met = effortMin > 0 ? clamp(total / (perMinPerMet * effortMin) + 1, 1, maxSustainedMet) : 1
        let spread = confidenceSpread(exercises, restMeasuredShare: split.restMeasuredShare)
        let uncertainty = max(25, (total * spread).rounded())

        let strengthEntries = entries.filter { !$0.lap }
        let totalReps = strengthEntries.reduce(0) { $0 + $1.reps }
        let weightedMuscles: Double = strengthEntries.reduce(0.0) { $0 + muscleFactor(exercises[$1.exerciseIndex]) * Double($1.reps) }
        let muscles = totalReps > 0
            ? clamp(weightedMuscles / Double(totalReps), 0.85, 1.18)
            : 1
        let cardioEntries = entries.filter(\.lap)
        let incline = averageIncline(cardioEntries.map(\.set))
        if split.restCapped { notes.append("rest-capped") }
        if split.effortSec > duration { notes.append("duration-shortfall") }
        let restPerSet = strengthEntries.isEmpty ? 0 : split.restSec / Double(strengthEntries.count)

        return .success(WorkoutCalorieEstimate(
            activeCalories: total, rangeLow: max(1, total - uncertainty), rangeHigh: min(100_000, total + uncertainty), intensity: intensity,
            met: round1(met), weightKg: round1(weight), durationSec: duration, effortSec: split.effortSec, idleSec: split.idleSec,
            methodVersion: methodVersion, hasCardio: !cardioEntries.isEmpty || hasCardio(exercises), items: items,
            breakdown: .init(reps: totalReps, sets: strengthEntries.count, workSec: split.workSec, restSec: split.restSec,
                             restPerSetSec: strengthEntries.isEmpty ? nil : restPerSet.rounded(),
                             restSource: sourceLabel(strengthEntries.map(\.restSource)),
                             restMeasuredShare: split.restMeasuredShare.map(round2), densityFactor: round2(densityFactor(restPerSet)),
                             muscleFactor: round2(muscles), timedSec: split.timedSec > 0 ? split.timedSec : nil, cardioSec: split.cardioSec,
                             cardioCalories: cardio.rounded(), strengthCalories: strength.rounded(), forfaitCalories: forfait.rounded(),
                             inclinePct: incline > 0 ? round2(incline) : nil, spread: round2(spread), notes: notes)))
    }

    /// Le cran proposé d'après les efforts notés.
    public static func suggestedIntensity(_ exercises: [CalorieExercise]) -> WorkoutIntensity {
        let values = exercises.flatMap(\.sets).compactMap(\.rpe).filter { $0 > 0 }.map { clamp($0, 1, 10) }
        guard !values.isEmpty else { return .moderate }
        let average = values.reduce(0, +) / Double(values.count)
        if average <= 5 { return .low }
        return average >= 8 ? .high : .moderate
    }

    /// La séance contient du cardio : on demande alors les pas.
    public static func hasCardio(_ exercises: [CalorieExercise]) -> Bool {
        exercises.contains { category(of: $0) == .cardio }
    }

    /// Des repos courts renchérissent chaque série, des repos longs la rendent moins coûteuse : ±15 % au plus.
    static func densityFactor(_ restPerSetSec: Double) -> Double {
        restPerSetSec > 0 ? clamp(1 + (120 - restPerSetSec) / 600, 0.9, 1.15) : 1
    }

    // MARK: Familles d'effort

    enum Category: String {
        case strength, cardio, mobility, sport
        /// Un tour porte son temps et aucun repos ; une série, un travail bref puis un repos.
        var isLap: Bool { self == .cardio || self == .sport }
    }

    static func category(of exercise: CalorieExercise) -> Category {
        if let known = Category(rawValue: normalized(exercise.info?.category ?? "")) { return known }
        let text = descriptor(exercise)
        let timed = exercise.sets.contains { ($0.durationSec ?? 0) > 0 || ($0.distanceKm ?? 0) > 0 }
        if timed || matches(text, "running|course|walking|marche|cycling|velo|bike|rowing|rameur|elliptical|natation|swim") { return .cardio }
        if matches(text, "mobility|mobilite|stretch|yoga|pilates") { return .mobility }
        return .strength
    }

    private static func descriptor(_ exercise: CalorieExercise) -> String {
        let info = exercise.info
        return normalized([info?.key, info?.name, info?.category, info?.equipment, info?.defaultUnit, exercise.customName]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
    }

    private static func normalized(_ text: String) -> String {
        let scalars = text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x0300...0x036F).contains($0.value) }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func displayName(_ exercise: CalorieExercise) -> String? {
        [exercise.info?.name, exercise.customName, exercise.name].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    private static func group(of exercise: CalorieExercise) -> String? {
        let text = exercise.supersetGroup?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    // MARK: Cardio

    private typealias Table = [WorkoutIntensity: Double]
    private static let strengthMet: Table = [.low: 3, .moderate: 4.2, .sustained: 4.9, .high: 5.6]
    private static let mobilityMet: Table = [.low: 2.3, .moderate: 2.8, .sustained: 3.15, .high: 3.5]
    private static let activityMet: Table = [.low: 4, .moderate: 6, .sustained: 7, .high: 8]
    /// L'intensité ne nuance que de 8 % un effort dont l'allure est mesurée.
    private static let paceFactor: Table = [.low: 0.92, .moderate: 0.95, .sustained: 0.975, .high: 1]
    private static let maxSustainedMet = 20.0
    private static let maxGrade = 40.0
    private static let walkReserveMet = 0.37

    private static let runPointsMph: [(Double, Double)] = [
        (4, 6.5), (4.5, 7.8), (5, 8.5), (5.5, 9.0), (6, 9.3), (6.7, 10.5), (7, 11.0), (7.5, 11.8),
        (8, 12.0), (8.6, 12.5), (9, 13.0), (10, 14.8), (11, 16.8), (12, 18.5), (13, 19.8), (14, 23.0),
    ]
    private static let runPoints: [(Double, Double)] = runPointsMph.map { ($0.0 * 1.609344, $0.1) }
    private static let walkPoints: [(Double, Double)] = [
        (2.5, 2.3), (3.5, 2.8), (4.0, 3.0), (5.0, 3.8), (6.0, 4.8), (6.8, 5.5), (7.6, 7.0), (8.4, 8.5),
    ]
    private static let namedCardio: [(pattern: String, met: Table)] = [
        ("corde|jump.?rope|skipping", [.low: 8.8, .moderate: 11, .sustained: 11.8, .high: 12.3]),
        ("stepper|stepmill|stair|escalier|climber", [.low: 6, .moderate: 8, .sustained: 9.3, .high: 11]),
        ("elliptical|elliptique", [.low: 4.5, .moderate: 5, .sustained: 7, .high: 9]),
        ("rowing|rameur|aviron", [.low: 5, .moderate: 7.3, .sustained: 8.5, .high: 11]),
        ("cycling|velo|bike|spinning|rpm", [.low: 4.8, .moderate: 6.8, .sustained: 8.8, .high: 11]),
        ("natation|swim|nage", [.low: 6, .moderate: 8, .sustained: 9, .high: 10]),
    ]

    private static func interpolate(_ points: [(Double, Double)], _ speed: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 1 }
        if speed <= first.0 { return first.1 }
        if speed >= last.0 { return last.1 }
        for i in 1..<points.count where speed <= points[i].0 {
            let (x0, y0) = points[i - 1], (x1, y1) = points[i]
            return y0 + (y1 - y0) * (speed - x0) / (x1 - x0)
        }
        return last.1
    }

    private static func withEffort(_ met: Double, _ intensity: WorkoutIntensity) -> Double {
        1 + max(0, met - 1) * paceFactor[intensity]!
    }

    private static func cyclingMet(_ speed: Double) -> Double {
        if speed < 16 { return 4 }
        if speed < 20 { return 6.8 }
        if speed < 23 { return 8 }
        return speed < 26 ? 10 : 12
    }

    private static let walking = "walking|marche|hiking|randonnee"
    private static let running = "running|course|jogging"

    /// Vrai : marche. Faux : course. Nil : pas un déplacement à pied.
    private static func isWalk(_ text: String, _ speed: Double) -> Bool? {
        if matches(text, walking) { return true }
        if matches(text, running) { return false }
        if matches(text, "treadmill|tapis") { return speed < 7 }
        return nil
    }

    private static func walkMet(_ speed: Double, _ gradePct: Double) -> Double {
        let metersPerMin = max(0, speed) * 1000 / 60
        let grade = clamp(gradePct, 0, maxGrade) / 100
        let acsm = (0.1 * metersPerMin + 1.8 * metersPerMin * grade + 3.5) / 3.5
        return max(interpolate(walkPoints, speed), acsm - walkReserveMet)
    }

    private static func runMet(_ speed: Double, _ gradePct: Double) -> Double {
        let metersPerMin = max(0, speed) * 1000 / 60
        return interpolate(runPoints, speed) + 0.9 * metersPerMin * (clamp(gradePct, 0, maxGrade) / 100) / 3.5
    }

    /// Un tapis non qualifié mélange marche et course entre 6 et 8 km/h.
    private static func footMet(_ text: String, _ speed: Double, _ grade: Double) -> Double {
        if matches(text, walking) { return walkMet(speed, grade) }
        if matches(text, running) { return runMet(speed, grade) }
        if speed <= 6 { return walkMet(speed, grade) }
        if speed >= 8 { return runMet(speed, grade) }
        let share = (speed - 6) / 2
        return walkMet(speed, grade) * (1 - share) + runMet(speed, grade) * share
    }

    /// La pente d'un tour : celle saisie, sinon le dénivelé rapporté à la distance.
    static func inclinePct(_ set: CalorieSet) -> Double {
        let declared = clamp(set.inclinePct ?? 0, 0, maxGrade)
        if declared > 0 { return declared }
        let gain = max(0, set.elevationGainM ?? 0)
        let meters = max(0, set.distanceKm ?? 0) * 1000
        return gain > 0 && meters > 0 ? clamp(gain / meters * 100, 0, maxGrade) : 0
    }

    private static func averageIncline(_ sets: [CalorieSet]) -> Double {
        var weighted = 0.0, weight = 0.0
        for set in sets {
            let duration = max(0, set.durationSec ?? 0)
            let share = duration > 0 ? duration : 1
            weighted += inclinePct(set) * share
            weight += share
        }
        return weight > 0 ? weighted / weight : 0
    }

    private static func lapEstimate(_ exercise: CalorieExercise, _ set: CalorieSet, category: Category, intensity: WorkoutIntensity,
                                    weightKg: Double) -> WorkoutCalorieEstimate.Lap {
        let effort = max(0, set.durationSec ?? 0)
        let distance = max(0, set.distanceKm ?? 0)
        let incline = inclinePct(set)
        let speed = effort > 0 && distance > 0 ? distance / (effort / 3600) : 0
        let text = descriptor(exercise)
        var met: Double
        var measured = false
        var note: String?
        if category != .cardio {
            met = activityMet[intensity]!
        } else if speed > 0, let walks = isWalk(text, speed) {
            met = min(maxSustainedMet, withEffort(footMet(text, speed, incline), intensity))
            measured = true
            if walks, incline > 0, walkMet(speed, incline) <= interpolate(walkPoints, speed) { note = "incline-below-floor" }
        } else if speed > 0, matches(text, "cycling|velo|bike") {
            met = withEffort(cyclingMet(speed), intensity)
            measured = true
        } else if let named = namedCardio.first(where: { matches(text, $0.pattern) }) {
            met = named.met[intensity]!
        } else {
            met = activityMet[intensity]!
            if incline > 0 { note = "incline-without-distance" }
        }
        if effort <= 0 { note = "lap-no-duration" }
        let kcal = effort > 0 ? (met - 1) * 3.5 * weightKg / 200 * (effort / 60) : 0
        return .init(effortSec: effort, speedKmh: speed > 0 ? round1(speed) : nil, inclinePct: incline > 0 ? round2(incline) : nil,
                     met: met, kcal: kcal, measured: measured, note: note)
    }

    // MARK: Musculation

    private static let secPerRep = 3.0
    private static let kcalPerRep: Table = [.low: 0.5, .moderate: 0.79, .sustained: 0.97, .high: 1.14]
    private static let defaultReps = 10
    private static let restBounds = (min: 30.0, max: 180.0)

    private static func repsLoadFactor(_ reps: Int) -> Double {
        clamp((1 + 10.0 / 30) / (1 + Double(max(1, reps)) / 30), 0.5, 1.2)
    }

    private static func workSec(_ set: CalorieSet) -> Double {
        let logged = max(0, set.durationSec ?? 0)
        let reps = Double(max(0, set.reps ?? 0))
        if logged > 0 { return max(logged, reps * secPerRep) }
        return (reps > 0 ? reps : Double(defaultReps)) * secPerRep
    }

    private static func countedReps(_ set: CalorieSet) -> Int {
        let reps = max(0, set.reps ?? 0)
        if reps > 0 { return reps }
        return (set.durationSec ?? 0) > 0 ? 0 : defaultReps
    }

    private static func loadFactor(_ set: CalorieSet, _ exercise: CalorieExercise, _ bodyWeight: Double) -> Double {
        guard bodyWeight > 0 else { return 1 }
        let relative = max(0, set.weightKg ?? 0) / bodyWeight
        let isBodyweight = matches(descriptor(exercise), "bodyweight|dips?|pull.?ups?|push.?ups?|chin.?ups?|calisthenics")
        let progress = clamp(isBodyweight ? relative / 1.25 : (relative - 0.75) / 1.25, 0, 1)
        return 1 + 0.2 * progress * progress
    }

    private static let large: Set<MuscleGroup> = [.quads, .hamstrings, .glutes, .legs, .back, .hips]
    private static let mid: Set<MuscleGroup> = [.chest, .shoulders]
    private static let small: Set<MuscleGroup> = [.biceps, .triceps, .forearms, .core, .calves]
    private static let bodyParts: [String: MuscleGroup] = [
        "upper legs": .legs, "lower legs": .calves, "upper arms": .biceps, "lower arms": .forearms, "waist": .core,
        "back": .back, "chest": .chest, "shoulders": .shoulders, "neck": .other,
    ]

    private static func muscleFactor(_ exercise: CalorieExercise) -> Double {
        guard let info = exercise.info else { return 1 }
        var groups = (info.primaryMuscles + [info.target].compactMap { $0 }).filter { !$0.isEmpty }.map(MuscleGroup.init(muscle:)).filter { $0 != .other }
        if groups.isEmpty, let part = bodyParts[normalized(info.bodyPart ?? "")] { groups = [part] }
        guard !groups.isEmpty else { return 1 }
        let compound = info.isCompound == true
        if groups.contains(where: large.contains) { return compound ? 1.15 : 1.1 }
        if groups.contains(where: mid.contains) { return compound ? 1.05 : 1 }
        return groups.allSatisfy(small.contains) ? 0.88 : 1
    }

    private static func setEstimate(_ entry: Entry, _ exercise: CalorieExercise, intensity: WorkoutIntensity, weightKg: Double,
                                    density: Double) -> (effortSec: Double, kcal: Double) {
        let perMinPerMet = 3.5 * weightKg / 200
        let work: Double
        if entry.timed {
            let met = (entry.category == .mobility ? mobilityMet : strengthMet)[intensity]!
            work = (met - 1) * perMinPerMet * (entry.workSec / 60)
        } else {
            let base: Double = Double(entry.reps) * repsLoadFactor(entry.reps) * kcalPerRep[intensity]!
            let effort: Double = muscleFactor(exercise) * loadFactor(entry.set, exercise, weightKg)
            work = base * effort * (weightKg / 75) * density
        }
        return (entry.workSec + entry.restSec, work + 0.25 * perMinPerMet * (entry.restSec / 60))
    }

    // MARK: La frise des séries

    enum RestSource: String {
        case none, superset, measured, planned
        case byDefault = "default"
    }

    struct Entry {
        var exerciseIndex: Int
        var setIndex: Int
        var set: CalorieSet
        var category: Category
        var lap: Bool
        var transition: Bool
        var workSec: Double
        var reps: Int
        var timed: Bool
        var restSec = 0.0
        var restSource = RestSource.none
    }

    /// Les séries dans l'ordre où elles ont été validées, chacune avec le repos qui la suit.
    struct Timeline {
        var entries: [Entry]
        var restMeasuredShare: Double?
        var restCapped = false

        init(_ exercises: [CalorieExercise], durationSec: Double) {
            // Le repos réglé d'un superset ne vaut qu'après le dernier exercice du groupe.
            var last: [String: (order: Int, index: Int)] = [:]
            for (index, exercise) in exercises.enumerated() {
                guard let key = WorkoutCalories.group(of: exercise) else { continue }
                let order = exercise.orderIndex ?? index
                if let current = last[key], (order, index) <= (current.order, current.index) { continue }
                last[key] = (order, index)
            }
            var all: [Entry] = []
            for (index, exercise) in exercises.enumerated() {
                let category = WorkoutCalories.category(of: exercise)
                let lap = category.isLap
                let transition = !lap && (WorkoutCalories.group(of: exercise).map { last[$0]?.index != index } ?? false)
                for (setIndex, set) in exercise.sets.enumerated() {
                    all.append(Entry(exerciseIndex: index, setIndex: setIndex, set: set, category: category, lap: lap, transition: transition,
                                     workSec: lap ? max(0, set.durationSec ?? 0) : WorkoutCalories.workSec(set),
                                     reps: lap ? 0 : WorkoutCalories.countedReps(set),
                                     timed: !lap && (set.durationSec ?? 0) > 0 && (set.reps ?? 0) <= 0))
                }
            }
            let place: (Entry, Entry) -> Bool = { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
            let stamped = all.filter { $0.set.loggedAt != nil }.sorted {
                let a = $0.set.loggedAt!, b = $1.set.loggedAt!
                return a == b ? place($0, $1) : a < b
            }
            entries = stamped + all.filter { $0.set.loggedAt == nil }.sorted(by: place)

            var measuredCount = 0, eligible = 0
            for index in entries.indices {
                let entry = entries[index]
                if entry.lap { continue }
                if entry.transition {
                    entries[index].restSec = 15
                    entries[index].restSource = .superset
                    continue
                }
                eligible += 1
                if let logged = entry.set.loggedAt, index + 1 < entries.count, let next = entries[index + 1].set.loggedAt {
                    // Au millième, comme l'horodatage envoyé au serveur.
                    let gap = ((next.timeIntervalSince(logged)) * 1000).rounded() / 1000
                    // Deux validations trop proches : une saisie en bloc, pas une mesure.
                    if gap >= 10 {
                        entries[index].restSec = clamp(gap - entries[index + 1].workSec, restBounds.min, restBounds.max)
                        entries[index].restSource = .measured
                        measuredCount += 1
                        continue
                    }
                }
                let planned = entry.set.restSec ?? exercises[entry.exerciseIndex].restSec
                entries[index].restSec = planned.map { clamp($0, restBounds.min, restBounds.max) } ?? 90
                entries[index].restSource = planned == nil ? .byDefault : .planned
            }
            restMeasuredShare = eligible > 0 ? Double(measuredCount) / Double(eligible) : nil

            // Les repos ne peuvent pas totaliser plus que ce que la séance a duré.
            let total = max(0, durationSec.rounded())
            guard total > 0 else { return }
            let work = entries.reduce(0) { $0 + $1.workSec }
            let rest = entries.reduce(0) { $0 + $1.restSec }
            let available = max(0, total - work)
            guard rest > available else { return }
            for index in entries.indices where !entries[index].lap {
                entries[index].restSec = (entries[index].restSec * (available / rest)).rounded()
            }
            restCapped = true
        }
    }

    /// Ce qui compte (travail, repos bornés, tours) et ce qui ne compte pas (le reste du chrono).
    struct Split {
        var effortSec: Double
        var idleSec: Double
        var cardioSec = 0.0
        var workSec = 0.0
        var restSec = 0.0
        var timedSec = 0.0
        var restMeasuredShare: Double?
        var restCapped = false
        var forfait = false

        init(_ timeline: Timeline, durationSec total: Double) {
            guard !timeline.entries.isEmpty else {
                // Aucune série détaillée : un forfait au temps, plafonné à 1 h 30.
                effortSec = min(total, 5_400)
                idleSec = max(0, total - effortSec)
                forfait = true
                return
            }
            var cardio = 0.0, work = 0.0, rest = 0.0, timed = 0.0
            for entry in timeline.entries {
                if entry.lap {
                    cardio += entry.workSec
                } else {
                    work += entry.workSec
                    rest += entry.restSec
                    if entry.timed { timed += entry.workSec }
                }
            }
            effortSec = (cardio + work + rest).rounded()
            idleSec = max(0, total - effortSec)
            cardioSec = cardio.rounded()
            workSec = work.rounded()
            restSec = rest.rounded()
            timedSec = timed.rounded()
            restMeasuredShare = timeline.restMeasuredShare
            restCapped = timeline.restCapped
        }
    }

    // MARK: Outils

    private static func sourceLabel(_ sources: [RestSource]) -> String? {
        let clean = Set(sources).subtracting([.none])
        return clean.count > 1 ? "mixed" : clean.first?.rawValue
    }

    /// La fourchette se resserre quand la séance est documentée ; 15 % au plus.
    private static func confidenceSpread(_ exercises: [CalorieExercise], restMeasuredShare: Double?) -> Double {
        let sets = exercises.flatMap(\.sets)
        var spread = 0.18
        if sets.isEmpty { spread += 0.06 }
        if (restMeasuredShare ?? 0) >= 0.5 { spread -= 0.04 }
        if sets.contains(where: { ($0.avgHr ?? 0) > 0 || ($0.maxHr ?? 0) > 0 }) { spread -= 0.04 }
        if !sets.isEmpty, Double(sets.filter { ($0.rpe ?? 0) > 0 }.count) >= Double(sets.count) / 2 { spread -= 0.03 }
        return clamp(spread, 0.1, 0.15)
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { max(low, min(high, value)) }
    private static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
    private static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}
