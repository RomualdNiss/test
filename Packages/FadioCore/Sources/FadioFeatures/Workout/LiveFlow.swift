import Foundation

// Ce que l'écran de séance montre, calculé depuis l'état : la suite des séries, les traits de l'en-tête, le pas de charge.

/// Une série à venir, dans l'ordre où on la fera.
public struct LiveUpcomingSet: Equatable, Identifiable, Sendable {
    public var exercise: LiveExercise
    public var set: LiveSet
    public var setIndex: Int

    public var id: String { exercise.id + "/" + set.id }
}

/// Les traits d'un exercice (ou d'un superset, ses tours mêlés) dans l'en-tête.
public struct LiveTickGroup: Equatable, Identifiable, Sendable {
    public enum Tick: Equatable, Sendable { case done, current, todo }

    public var id: String
    public var ticks: [Tick]
}

public extension LiveWorkoutState {
    /// Les séries qui suivront celle en cours, supersets enchaînés comme le fera le moteur.
    func upcomingSets(limit: Int) -> [LiveUpcomingSet] {
        guard limit > 0, let first = position else { return [] }
        var copy = self
        var place = first
        var result: [LiveUpcomingSet] = []
        while result.count < limit {
            copy.exercises[place.exerciseIndex].sets[place.setIndex].completed = true
            guard let id = copy.next(afterCompletingIn: place.exerciseIndex, setIndex: place.setIndex).exerciseID,
                  let e = copy.index(ofExercise: id), let s = copy.exercises[e].firstIncompleteIndex else { break }
            result.append(LiveUpcomingSet(exercise: exercises[e], set: exercises[e].sets[s], setIndex: s))
            place = LivePosition(exerciseIndex: e, setIndex: s)
        }
        return result
    }

    /// Un trait par série, groupés par exercice ou par superset.
    var tickGroups: [LiveTickGroup] {
        let current = position
        func tick(_ e: Int, _ s: Int) -> LiveTickGroup.Tick {
            if exercises[e].sets[s].completed { return .done }
            return current?.exerciseIndex == e && current?.setIndex == s ? .current : .todo
        }
        return exercises.indices.compactMap { e in
            let members = supersetMembers(of: e)
            // Le superset tient dans le groupe de son premier exercice.
            guard members.first == e else { return nil }
            let rounds = members.map { exercises[$0].sets.count }.max() ?? 0
            let ticks = (0..<rounds).flatMap { round in members.filter { exercises[$0].sets.indices.contains(round) }.map { tick($0, round) } }
            return ticks.isEmpty ? nil : LiveTickGroup(id: exercises[e].id, ticks: ticks)
        }
    }
}

public extension LiveExercise {
    /// Le pas de charge des boutons − et + : fin aux petits haltères, 2,5 kg à la barre et aux machines.
    var loadStepKg: Double {
        LoadStep.kg(equipment: info?.equipment, weightKg: sets.compactMap(\.weightKg).max() ?? previous?.weightKg ?? 0)
    }

    /// La pente ne se demande que pour ce qui se fait à pied (même règle que la webapp).
    var asksSlope: Bool {
        guard isCardio else { return false }
        let text = [name, info?.key, info?.name].compactMap { $0 }.joined(separator: " ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return text.range(of: "walking|marche|running|course|jogging|treadmill|tapis|hiking|randonnee", options: .regularExpression) != nil
    }

    /// Le cardio déjà fait dans cet exercice.
    var completedLaps: [LiveSet] { sets.filter(\.completed) }
}

public extension LivePrevious {
    /// La dernière séance d'une progression, sans compter celle en cours.
    init?(_ progression: ExerciseProgression, excluding sessionId: String?, today: DayKey) {
        let points = progression.points.filter { $0.sessionId == nil || $0.sessionId != sessionId }
        let oldest = DayKey("1970-01-01")!
        guard let last = points.max(by: { ($0.day ?? oldest) < ($1.day ?? oldest) }) ?? points.last else { return nil }
        let sets = (last.sets ?? []).filter { $0.isWarmup != true }.map {
            LivePreviousSet(weightKg: $0.weightKg, reps: $0.reps, durationSec: $0.durationSec, distanceKm: $0.distanceKm)
        }
        // Les répétitions de la série la plus lourde : `bestReps` peut venir d'une série bien plus légère.
        self.init(weightKg: last.bestWeightKg, reps: LoadEffort(last)?.reps ?? last.bestReps, day: last.day, sets: sets.isEmpty ? nil : sets)
        trend = progression.loadTrend(today: today, excluding: sessionId)
    }
}
