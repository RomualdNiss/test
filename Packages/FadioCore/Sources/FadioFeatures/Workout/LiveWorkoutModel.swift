import Foundation
import Observation

/// Le moteur de la séance en direct.
///
/// Tout geste modifie d'abord l'état local (enregistré sur disque), puis part dans la file d'écritures :
/// une séance entière peut se faire hors ligne. Les objets créés sur l'iPhone (séance, exercices, séries)
/// reçoivent un `LocalID`, que la file remplace par l'identifiant du serveur au moment de l'envoi.
@MainActor
@Observable
public final class LiveWorkoutModel {
    public enum Phase: Equatable {
        case idle
        case starting
        case active
        /// Séance terminée : `sessionId` (serveur ou local) pour le bilan.
        case finished(sessionId: String)
        case failed(APIError)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var state: LiveWorkoutState?
    /// La dernière séance terminée sur cet iPhone (pour un bilan immédiat, même hors ligne).
    public private(set) var lastFinished: LiveWorkoutState?
    /// Dernière écriture impossible à mettre dans la file (disque plein, déconnecté).
    public private(set) var lastWriteError: APIError?
    /// Repos par défaut (secondes) quand l'exercice n'en fixe pas.
    public var defaultRestSec: Double = LiveWorkoutAssumptions.defaultRestSec
    /// Appelé après chaque changement d'état (Live Activity, notification de fin de repos…).
    @ObservationIgnored public var onChange: ((LiveWorkoutState?) -> Void)?
    /// Les exercices d'une séance construite sur l'iPhone (séance express, séance à deux), pris par
    /// le prochain démarrage `.empty` puis oubliés. Évite d'ajouter un cas au contrat `WorkoutStart`.
    public var pendingPlan: [LivePlanItem]?
    /// Ce qu'on a choisi dans « Avant de commencer » (ordre, remplacements, charges), pris par le prochain démarrage.
    public var pendingPreparation: WorkoutPreparation?
    /// La fiche d'un exercice dans le catalogue gardé sur l'iPhone : elle complète ceux que le serveur rend sans muscles.
    @ObservationIgnored public var catalogLookup: ((String) -> Exercise?)?
    /// Ce qu'on a enregistré avec la dernière séance terminée (pour le bilan).
    public private(set) var lastCompletion: WorkoutCompletion?

    @ObservationIgnored private var trends: (sessionId: String, byExercise: [String: LoadTrend])?
    private let context: FadioContext
    private let store: LiveWorkoutStoring
    private let resolver: LocalIDResolving?
    private let deviceId: String?

    public init(context: FadioContext, store: LiveWorkoutStoring, resolver: LocalIDResolving? = nil, deviceId: String? = nil) {
        self.context = context
        self.store = store
        self.resolver = resolver
        self.deviceId = deviceId
    }

    public var hasActiveSession: Bool { state != nil }

    /// Recharge la séance gardée sur disque (au lancement). Rend vrai s'il y en a une.
    @discardableResult
    public func restore() -> Bool {
        guard state == nil, let saved = store.load() else { return state != nil }
        state = saved
        phase = .active
        fillInfo()
        notify()
        return true
    }

    // MARK: Démarrer

    public func start(_ start: WorkoutStart) async {
        if state == nil { restore() }
        if state != nil {
            // Une séance est déjà en cours sur cet iPhone : on la garde (jamais deux à la fois).
            phase = .active
            return
        }
        phase = .starting
        let preparation = pendingPreparation
        pendingPreparation = nil
        do {
            switch start {
            case .empty(let name):
                let plan = pendingPlan
                pendingPlan = nil
                try await createSession(name: name, routine: nil, routineDay: nil, plan: plan ?? [], preparation: nil)
            case .routineDay(let routineId, let dayId, let name):
                let day = await loadRoutineDay(routineId: routineId, dayId: dayId)
                try await createSession(name: name, routine: routineId, routineDay: day ?? RoutineDay(id: dayId, name: name), preparation: preparation)
            case .planned(let sessionId):
                try await adoptServerSession(sessionId, startIt: true, preparation: preparation)
            case .resume(let sessionId):
                try await adoptServerSession(sessionId, startIt: false, preparation: nil)
            }
            phase = .active
            fillInfo()
            persist()
            await loadPrevious()
        } catch let error as APIError {
            phase = .failed(error)
        } catch {
            phase = .failed(APIError(kind: .transport, detail: String(describing: error)))
        }
    }

    private func createSession(name: String?, routine: String?, routineDay: RoutineDay?, plan: [LivePlanItem] = [],
                               preparation: WorkoutPreparation?) async throws {
        let now = context.now()
        let local = LocalID()
        // Le serveur copie les exercices si on envoie le jour. On les écrit ici un par un
        // pour relier chaque série hors ligne à son exercice sans créer de doublons.
        let input = WorkoutSessionInput(name: name, entryDate: context.today, status: .inProgress,
                                        sourceRoutineId: routine, sourceRoutineDayId: nil)
        try await context.writer.enqueue(try Endpoints.createWorkoutSession(input), label: name,
                                         produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.session))
        var exercises = Self.exercises(of: routineDay, lookup: catalogLookup)
        if routineDay == nil {
            exercises = plan.map { item in
                let info = catalogLookup?(item.exerciseId).map(LiveExerciseInfo.init)
                return LiveExercise(id: LocalID().rawValue, exerciseId: item.exerciseId, name: item.name, restSec: item.restSec,
                                    supersetGroup: item.supersetGroup,
                                    target: LiveTarget(sets: item.sets, repMin: item.repMin, repMax: item.repMax),
                                    sets: Self.plannedSets(for: LiveExerciseKind(info: info), count: item.sets, reps: item.target.minimumReps),
                                    info: info)
            }
        }
        if let preparation { exercises = preparation.applied(to: exercises).exercises }
        state = LiveWorkoutState(sessionId: local.rawValue, name: name, day: context.today, startedAt: now,
                                 sourceRoutineId: routine, sourceRoutineDayId: routineDay?.id, exercises: exercises,
                                 currentExerciseID: exercises.first?.id,
                                 needsRoutineReconcile: false)
        await write(try Endpoints.startWorkoutSession(local.rawValue, WorkoutDeviceInput(deviceId: deviceId)), label: name)
        // Un exercice retiré avant de commencer peut laisser son partenaire de superset seul.
        if preparation != nil { _ = dissolveLoneGroups() }
        for (index, exercise) in (state?.exercises ?? []).enumerated() {
            await enqueueAddExercise(exercise, orderIndex: index)
        }
    }

    private func adoptServerSession(_ sessionId: String, startIt: Bool, preparation: WorkoutPreparation?) async throws {
        let fresh: Fresh<WorkoutSessionEnvelope> = try await context.reader.fetch(Endpoints.workoutSession(sessionId))
        guard let session = fresh.value.session else { throw APIError(kind: .notFound, status: 404) }
        var startedAt = WorkoutDates.parse(session.startedAt) ?? context.now()
        if !startIt, let live: Fresh<LiveSessionState> = try? await context.reader.fetch(Endpoints.liveWorkoutSession(sessionId)),
           let elapsed = live.value.elapsedSec {
            startedAt = context.now().addingTimeInterval(-elapsed)
        }
        if startIt { startedAt = context.now() }
        let known = Self.exercises(of: session, lookup: catalogLookup)
        let prepared = preparation?.applied(to: known) ?? WorkoutPreparation.Result(exercises: known)
        let exercises = prepared.exercises
        var newState = LiveWorkoutState(sessionId: session.id, name: session.name, day: session.entryDay ?? context.today,
                                        startedAt: startedAt, sourceRoutineId: session.sourceRoutineId,
                                        sourceRoutineDayId: session.sourceRoutineDayId, exercises: exercises,
                                        wasPlanned: startIt && session.statusValue == .planned, notes: session.notes,
                                        draftState: session.draftState)
        newState.currentExerciseID = newState.position.map { exercises[$0.exerciseIndex].id } ?? exercises.first?.id
        state = newState
        if startIt {
            await write(try Endpoints.startWorkoutSession(session.id, WorkoutDeviceInput(deviceId: deviceId)), label: session.name)
        }
        guard prepared.exercises.map(\.id) != known.map(\.id) else { return }
        // Ce qu'on a changé avant de commencer part maintenant.
        let alone = dissolveLoneGroups()
        for id in prepared.removed { await write(Endpoints.deleteSessionExercise(sessionId: session.id, id), label: nil) }
        for (index, exercise) in (state?.exercises ?? []).enumerated() where prepared.added.contains(exercise.id) {
            await enqueueAddExercise(exercise, orderIndex: index)
        }
        await sendUngrouped(alone.filter { !prepared.added.contains($0) })
        await sendOrder()
    }

    /// La fiche d'un exercice : celle du serveur, à défaut celle du catalogue, avec le type de saisie choisi.
    private static func catalogInfo(_ exercise: Exercise?, id: String?, lookup: ((String) -> Exercise?)?) -> LiveExerciseInfo? {
        let known = id.flatMap { lookup?($0) }
        var info = (exercise ?? known).map(LiveExerciseInfo.init)
        if let choice = known?.unitChoice { info?.unitChoice = choice }
        return info
    }

    /// Les exercices d'un jour de programme, prêts à être faits.
    static func exercises(of day: RoutineDay?, lookup: ((String) -> Exercise?)?) -> [LiveExercise] {
        (day?.sortedExercises ?? []).compactMap { item in
            guard let exerciseId = item.exerciseId else { return nil }
            let info = catalogInfo(item.exercise, id: exerciseId, lookup: lookup)
            return LiveExercise(
                id: LocalID().rawValue, exerciseId: exerciseId, name: item.displayName ?? "",
                restSec: item.restSecDefault, supersetGroup: item.supersetGroup,
                target: LiveTarget(sets: item.targetSets, repMin: item.repRangeMin, repMax: item.repRangeMax), notes: item.notes,
                sets: plannedSets(for: LiveExerciseKind(info: info), count: item.targetSets, reps: item.target.minimumReps), info: info)
        }
    }

    /// Les exercices d'une séance du serveur, séries prévues comprises.
    static func exercises(of session: WorkoutSession, lookup: ((String) -> Exercise?)?) -> [LiveExercise] {
        session.sortedExercises.map { item -> LiveExercise in
            let info = catalogInfo(item.exercise, id: item.exerciseId, lookup: lookup)
            let kind = LiveExerciseKind(info: info)
            // La base garde 0 pour « non renseigné » dans les champs du cardio.
            func present(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }
            var sets = item.sortedSets.map {
                LiveSet(id: $0.id, weightKg: $0.weightKg, reps: $0.reps, setType: $0.setTypeValue, completed: $0.isCompleted,
                        completedAt: $0.isCompleted ? WorkoutDates.parse($0.loggedAt) : nil, isPersisted: true, rpe: present($0.rpe),
                        durationSec: present($0.durationSec), distanceKm: present($0.distanceKm), inclinePct: present($0.avgInclinePct),
                        elevationGainM: present($0.elevationGainM), avgHr: present($0.avgHr), maxHr: present($0.maxHr))
            }
            let planned: Int
            if kind == .cardio {
                planned = sets.isEmpty ? LiveWorkoutAssumptions.cardioPlannedSets : 0
            } else {
                planned = max(item.targetSets ?? 0, sets.isEmpty ? LiveWorkoutAssumptions.defaultPlannedSets : 0) - sets.count
            }
            if planned > 0 {
                let last = sets.last
                sets += plannedSets(count: planned, reps: last?.reps, weight: last?.weightKg)
            }
            return LiveExercise(id: item.id, exerciseId: item.exerciseId ?? "", name: item.name ?? "", restSec: item.restSecDefault,
                                supersetGroup: item.supersetGroup, target: item.targetSets.map { LiveTarget(sets: $0) },
                                notes: item.notes, sets: sets, info: info)
        }
    }

    private func loadRoutineDay(routineId: String, dayId: String) async -> RoutineDay? {
        guard let fresh: Fresh<RoutineEnvelope> = try? await context.reader.fetch(Endpoints.routine(routineId)) else { return nil }
        return fresh.value.routine?.days?.first { $0.id == dayId }
    }

    static func plannedSets(count: Int?, reps: Int?, weight: Double?) -> [LiveSet] {
        let n = max(count ?? LiveWorkoutAssumptions.defaultPlannedSets, 1)
        return (0..<n).map { _ in LiveSet(weightKg: weight, reps: reps) }
    }

    static func plannedSets(for kind: LiveExerciseKind, count: Int?, reps: Int?) -> [LiveSet] {
        switch kind {
        case .strength: return plannedSets(count: count, reps: reps, weight: nil)
        case .hold: return plannedSets(count: count, reps: nil, weight: nil)
        case .cardio: return plannedSets(count: LiveWorkoutAssumptions.cardioPlannedSets, reps: nil, weight: nil)
        }
    }

    /// Complète les exercices sans fiche avec le catalogue de l'iPhone (séance gardée par une ancienne version, réseau absent au départ),
    /// et reprend le type de saisie choisi pour chacun.
    public func fillInfo() {
        guard let exercises = state?.exercises, let catalogLookup else { return }
        for exercise in exercises {
            guard let found = catalogLookup(exercise.exerciseId) else { continue }
            if exercise.info == nil {
                apply(LiveExerciseInfo(found), to: exercise.id)
            } else if let choice = found.unitChoice {
                retype(exercise.id, choice: choice)
            }
        }
    }

    /// « Type d'exercice » : change ce qu'on saisit (poids, durée ou cardio), pour cet exercice du catalogue.
    /// Les séries faites gardent leurs valeurs.
    public func setKind(_ kind: LiveExerciseKind, exerciseId: String) {
        for exercise in state?.exercises ?? [] where exercise.exerciseId == exerciseId {
            retype(exercise.id, choice: kind.unitChoice.rawValue)
        }
        persist()
    }

    private func retype(_ exerciseID: String, choice: String) {
        guard let e = state?.index(ofExercise: exerciseID), let old = state?.exercises[e], old.info?.unitChoice != choice else { return }
        var info = old.info ?? catalogLookup?(old.exerciseId).map(LiveExerciseInfo.init) ?? LiveExerciseInfo(name: old.name)
        info.unitChoice = choice
        state?.exercises[e].info = info
        let kind = LiveExerciseKind(info: info)
        guard kind != old.kind else { return }
        if state?.cardio?.exerciseID == exerciseID { state?.cardio = nil }
        let untouched = old.sets.allSatisfy { !$0.completed && !$0.isPersisted }
        if untouched, kind == .cardio || old.kind == .cardio {
            // Un cardio n'a qu'un tour prévu ; une série de poids en a plusieurs.
            state?.exercises[e].sets = Self.plannedSets(for: kind, count: old.target?.sets, reps: old.target?.setTarget.minimumReps)
        } else {
            for s in old.sets.indices where !old.sets[s].completed {
                if kind == .strength {
                    state?.exercises[e].sets[s].durationSec = nil
                    state?.exercises[e].sets[s].distanceKm = nil
                } else {
                    state?.exercises[e].sets[s].weightKg = nil
                    state?.exercises[e].sets[s].reps = nil
                }
            }
        }
        if let previous = old.previous { applyPrevious(previous, to: exerciseID) }
    }

    private func apply(_ info: LiveExerciseInfo, to exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID), state?.exercises[e].info == nil else { return }
        state?.exercises[e].info = info
        // On découvre que c'est du cardio : un tour prévu suffit, si rien n'est encore commencé.
        if LiveExerciseKind(info: info) == .cardio, let sets = state?.exercises[e].sets, sets.count > 1,
           sets.allSatisfy({ !$0.completed && !$0.isPersisted }) {
            state?.exercises[e].sets = Self.plannedSets(for: .cardio, count: nil, reps: nil)
        }
    }

    /// Remplit les séries prévues vides avec ce qu'on a fait la dernière fois (meilleure série).
    public func loadPrevious() async {
        guard let exercises = state?.exercises else { return }
        for exercise in exercises where (exercise.previous == nil || exercise.info == nil) && !exercise.exerciseId.isEmpty {
            guard let fresh: Fresh<ExerciseProgression> = try? await context.reader.fetch(
                Endpoints.exerciseProgression(exercise.exerciseId, limit: 5)) else { continue }
            if let info = Self.catalogInfo(fresh.value.exercise, id: exercise.exerciseId, lookup: catalogLookup) { apply(info, to: exercise.id) }
            // La préparation a déjà donné la dernière fois ; il ne manquait que les muscles.
            guard exercise.previous == nil, let previous = LivePrevious(fresh.value, excluding: state?.sessionId) else { continue }
            applyPrevious(previous, to: exercise.id)
        }
        persist()
        await loadTrends()
    }

    /// Les charges qui bloquent, lues une fois par séance, sans retarder les valeurs de la dernière fois.
    private func loadTrends() async {
        guard let sessionId = state?.sessionId,
              state?.exercises.contains(where: { $0.kind == .strength && $0.previous != nil && $0.previous?.trend == nil }) == true else { return }
        if trends?.sessionId != sessionId {
            guard let byExercise = await LoadTrend.load(reader: context.reader, today: context.today) else { return }
            trends = (sessionId: sessionId, byExercise: byExercise)
        }
        guard let known = trends?.byExercise, !known.isEmpty, state?.sessionId == sessionId else { return }
        for e in state?.exercises.indices ?? 0..<0 {
            guard let exercise = state?.exercises[e], exercise.previous?.trend == nil, let trend = known[exercise.exerciseId] else { continue }
            state?.exercises[e].previous?.trend = trend
        }
        persist()
    }

    /// Note la dernière performance et préremplit les séries prévues qui n'ont pas de valeur.
    public func applyPrevious(_ previous: LivePrevious, to exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID) else { return }
        state?.exercises[e].previous = previous
        if state?.exercises[e].kind == .hold {
            for s in state?.exercises[e].sets.indices ?? 0..<0 {
                guard let set = state?.exercises[e].sets[s], !set.completed, !set.isPersisted, set.durationSec == nil else { continue }
                state?.exercises[e].sets[s].durationSec = previous.set(at: s)?.durationSec
            }
        }
        // Ni poids ni répétitions sur une course : sa dernière fois se reprend d'un appui.
        guard state?.exercises[e].kind == .strength else { return notify() }
        let targetReps = state?.exercises[e].target?.setTarget.minimumReps
        for s in state?.exercises[e].sets.indices ?? 0..<0 {
            guard let set = state?.exercises[e].sets[s], !set.completed, !set.isPersisted else { continue }
            if set.weightKg == nil { state?.exercises[e].sets[s].weightKg = previous.weightKg }
            if set.reps == nil { state?.exercises[e].sets[s].reps = targetReps ?? previous.reps }
        }
        notify()
    }

    // MARK: Séries

    /// La série à faire maintenant.
    public var current: (exercise: LiveExercise, set: LiveSet, setNumber: Int)? {
        guard let state, let position = state.position else { return nil }
        let exercise = state.exercises[position.exerciseIndex]
        return (exercise, exercise.sets[position.setIndex], position.setIndex + 1)
    }

    /// La série qui suivra la série en cours (« Ensuite : … »).
    public var upcoming: (exercise: LiveExercise, set: LiveSet)? {
        state?.upcoming
    }

    public func adjustCurrentWeight(by delta: Double) {
        guard let position = state?.position else { return }
        let value = state?.exercises[position.exerciseIndex].sets[position.setIndex].weightKg ?? 0
        state?.exercises[position.exerciseIndex].sets[position.setIndex].weightKg = max(0, (value + delta) * 100).rounded() / 100
        persist()
    }

    public func adjustCurrentReps(by delta: Int) {
        guard let position = state?.position else { return }
        let value = state?.exercises[position.exerciseIndex].sets[position.setIndex].reps ?? 0
        state?.exercises[position.exerciseIndex].sets[position.setIndex].reps = max(0, value + delta)
        persist()
    }

    /// Change le poids ou les répétitions d'une série (faite ou non). Une série déjà envoyée est corrigée sur le serveur.
    public func update(exerciseID: String, setID: String, weightKg: Double?? = nil, reps: Int?? = nil, setType: WorkoutSetType? = nil) async {
        guard let (e, s) = locate(exerciseID, setID) else { return }
        if let weightKg { state?.exercises[e].sets[s].weightKg = weightKg.map { max(0, $0) } }
        if let reps { state?.exercises[e].sets[s].reps = reps.map { max(0, $0) } }
        if let setType { state?.exercises[e].sets[s].setType = setType }
        persist()
        guard let set = state?.exercises[e].sets[s], set.isPersisted else { return }
        await write(try? Endpoints.updateWorkoutSet(sessionExerciseId: exerciseID, set.id,
                                                   SetInput(reps: set.reps, weightKg: set.weightKg, setType: set.setType)),
                    label: label(e, set))
    }

    /// Change une série librement (effort, type, champs du cardio). Une série déjà validée est corrigée sur le serveur ;
    /// les autres partent quand on les valide.
    public func edit(exerciseID: String, setID: String, _ change: (inout LiveSet) -> Void) async {
        guard let (e, s) = locate(exerciseID, setID), var set = state?.exercises[e].sets[s] else { return }
        let before = set
        change(&set)
        guard set != before else { return }
        state?.exercises[e].sets[s] = set
        persist()
        guard set.isPersisted, set.completed else { return }
        await write(try? Endpoints.updateWorkoutSet(sessionExerciseId: exerciseID, set.id, input(for: set), clearing: Self.cleared(before, set)),
                    label: label(e, set))
    }

    private func input(for set: LiveSet) -> SetInput {
        SetInput(reps: set.reps, weightKg: set.weightKg, rpe: set.rpe, setType: set.setType, durationSec: set.durationSec?.rounded(),
                 distanceKm: set.distanceKm, avgHr: set.avgHr?.rounded(), maxHr: set.maxHr?.rounded(), elevationGainM: set.elevationGainM,
                 avgInclinePct: set.inclinePct)
    }

    /// Les champs qu'on vient de vider : un champ absent garderait l'ancienne valeur sur le serveur.
    private static func cleared(_ before: LiveSet, _ after: LiveSet) -> [String] {
        let known = emptyFields(before)
        return emptyFields(after).filter { !known.contains($0) }
    }

    private static func emptyFields(_ set: LiveSet) -> [String] {
        let fields: [(String, Bool)] = [
            ("rpe", set.rpe == nil), ("durationSec", set.durationSec == nil), ("distanceKm", set.distanceKm == nil),
            ("avgInclinePct", set.inclinePct == nil), ("elevationGainM", set.elevationGainM == nil),
            ("avgHr", set.avgHr == nil), ("maxHr", set.maxHr == nil),
        ]
        return fields.filter(\.1).map(\.0)
    }

    /// « Série faite » : valide la série en cours et lance le repos.
    public func completeCurrentSet() async {
        guard let position = state?.position, let exerciseID = state?.exercises[position.exerciseIndex].id,
              let setID = state?.exercises[position.exerciseIndex].sets[position.setIndex].id else { return }
        await complete(exerciseID: exerciseID, setID: setID)
    }

    /// « Valider tout le tour » : fait d'un coup les séries qui restent dans le tour du superset,
    /// avec leurs charges et répétitions affichées, puis lance le repos.
    public func completeCurrentRound() async {
        guard let round = state?.round else { return await completeCurrentSet() }
        let pending = round.remaining.map { (exerciseID: $0.exercise.id, setID: $0.set.id) }
        for item in pending {
            await complete(exerciseID: item.exerciseID, setID: item.setID)
        }
    }

    /// Valide une série précise (aussi depuis la liste).
    public func complete(exerciseID: String, setID: String) async {
        guard let (e, s) = locate(exerciseID, setID), state?.exercises[e].sets[s].completed == false else { return }
        let now = context.now()
        state?.exercises[e].sets[s].completed = true
        state?.exercises[e].sets[s].completedAt = now
        guard var set = state?.exercises[e].sets[s] else { return }
        if state?.cardio?.setID == setID {
            // Valider pendant que le chrono tourne l'arrête sur sa valeur.
            if let elapsed = state?.cardio?.elapsed(at: now), elapsed >= 1 { set.durationSec = elapsed.rounded() }
            state?.cardio = nil
            state?.exercises[e].sets[s] = set
        }
        var input = self.input(for: set)
        input.setIndex = s + 1
        input.completed = true
        input.loggedAt = WorkoutDates.string(now)
        if set.isPersisted {
            // Rouverte puis revalidée : ce qu'on a vidé entre-temps doit l'être aussi sur le serveur.
            await write(try? Endpoints.updateWorkoutSet(sessionExerciseId: exerciseID, set.id, input, clearing: Self.emptyFields(set)), label: label(e, set))
        } else {
            let local = LocalID()
            set.id = local.rawValue
            set.isPersisted = true
            state?.exercises[e].sets[s] = set
            await write(try? Endpoints.addWorkoutSet(sessionExerciseId: exerciseID, input), label: label(e, set),
                        produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.set))
        }
        // Préremplit la série suivante du même exercice avec ce qu'on vient de faire (un nouveau tour de cardio part vide).
        if state?.exercises[e].isCardio != true, let nextIndex = state?.exercises[e].firstIncompleteIndex, let next = state?.exercises[e].sets[nextIndex], !next.isPersisted {
            if next.weightKg == nil { state?.exercises[e].sets[nextIndex].weightKg = set.weightKg }
            if next.reps == nil { state?.exercises[e].sets[nextIndex].reps = set.reps }
            if next.durationSec == nil { state?.exercises[e].sets[nextIndex].durationSec = set.durationSec }
        }
        guard let current = state else { return }
        let next = current.next(afterCompletingIn: e, setIndex: s)
        state?.currentExerciseID = next.exerciseID ?? exerciseID
        // Un tour de cardio ne lance pas de repos, sauf au bout d'un circuit.
        let skipsRest = current.exercises[e].isCardio && current.supersetMembers(of: e).count == 1
        if next.rest, next.exerciseID != nil, !skipsRest {
            let seconds = current.restSec(after: e) ?? defaultRestSec
            state?.rest = seconds > 0 ? RestTimer(startedAt: now, endsAt: now.addingTimeInterval(seconds), totalSec: seconds) : nil
        } else {
            state?.rest = nil
        }
        persist()
    }

    /// Annule la validation d'une série.
    public func uncomplete(exerciseID: String, setID: String) async {
        guard let (e, s) = locate(exerciseID, setID), let set = state?.exercises[e].sets[s], set.completed else { return }
        state?.exercises[e].sets[s].completed = false
        state?.exercises[e].sets[s].completedAt = nil
        state?.currentExerciseID = exerciseID
        persist()
        await write(try? Endpoints.updateWorkoutSet(sessionExerciseId: exerciseID, set.id, SetInput(completed: false)), label: label(e, set))
    }

    /// Ajoute une série prévue (copie de la dernière).
    public func addSet(to exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID) else { return }
        let last = state?.exercises[e].sets.last
        let isCardio = state?.exercises[e].isCardio == true
        state?.exercises[e].sets.append(LiveSet(weightKg: last?.weightKg, reps: last?.reps, setType: .normal,
                                                durationSec: isCardio ? nil : last?.durationSec))
        persist()
    }

    public func deleteSet(exerciseID: String, setID: String) async {
        guard let (e, s) = locate(exerciseID, setID), let set = state?.exercises[e].sets[s] else { return }
        state?.exercises[e].sets.remove(at: s)
        dropOrphanCardio()
        persist()
        if set.isPersisted {
            await write(Endpoints.deleteWorkoutSet(sessionExerciseId: exerciseID, set.id), label: label(e, set))
        }
    }

    // MARK: Aides en séance (refonte)

    /// L'effort ressenti de la série en cours (envoyé quand on la valide).
    public func setCurrentRPE(_ rpe: Double?) {
        guard let position = state?.position else { return }
        state?.exercises[position.exerciseIndex].sets[position.setIndex].rpe = rpe.map { min(10, max(1, $0)) }
        persist()
    }

    /// « Appliquer la perf précédente » : poids et répétitions de la dernière fois sur les séries restantes
    /// (prévues, pas encore envoyées).
    public func applyPreviousToRemaining(exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID), let previous = state?.exercises[e].previous else { return }
        for s in state?.exercises[e].sets.indices ?? 0..<0 {
            guard let set = state?.exercises[e].sets[s], !set.completed, !set.isPersisted else { continue }
            if let weight = previous.weightKg { state?.exercises[e].sets[s].weightKg = weight }
            if let reps = previous.reps { state?.exercises[e].sets[s].reps = reps }
        }
        persist()
    }

    /// La charge suggérée pour l'exercice en cours, d'après la dernière fois et la cible.
    public func suggestion(for exercise: LiveExercise, increment: Double = 2.5) -> LoadSuggestion? {
        guard let previous = exercise.previous else { return nil }
        return LoadSuggestion.next(after: previous, target: exercise.target?.setTarget, increment: increment)
    }

    /// Applique une charge (suggestion) à la série en cours et aux séries restantes pas encore envoyées.
    public func applyLoad(weightKg: Double, reps: Int, to exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID) else { return }
        for s in state?.exercises[e].sets.indices ?? 0..<0 {
            guard let set = state?.exercises[e].sets[s], !set.completed, !set.isPersisted else { continue }
            state?.exercises[e].sets[s].weightKg = max(0, weightKg)
            state?.exercises[e].sets[s].reps = max(0, reps)
        }
        persist()
    }

    /// Remplace un exercice par un équivalent. Les séries déjà faites restent sur l'ancien ; les séries
    /// restantes passent sur le nouveau, placé juste après (ou à sa place si rien n'était fait).
    public func replaceExercise(_ exerciseID: String, with exercise: Exercise) async {
        guard let e = state?.index(ofExercise: exerciseID), let old = state?.exercises[e] else { return }
        let remaining = old.sets.filter { !$0.completed }.count
        let replacement = LiveExercise(id: LocalID().rawValue, exerciseId: exercise.id, name: exercise.displayName ?? "",
                                       restSec: old.restSec, supersetGroup: old.supersetGroup, target: old.target, notes: nil,
                                       sets: Self.plannedSets(for: LiveExerciseKind(info: LiveExerciseInfo(exercise)), count: max(remaining, 1),
                                                              reps: old.target?.setTarget.minimumReps),
                                       info: LiveExerciseInfo(exercise))
        let keepsOld = old.completedSets > 0
        if keepsOld {
            // Les séries prévues (non envoyées) de l'ancien exercice disparaissent.
            let persistedPending = old.sets.filter { !$0.completed && $0.isPersisted }
            state?.exercises[e].sets.removeAll { !$0.completed }
            state?.exercises.insert(replacement, at: e + 1)
            state?.currentExerciseID = replacement.id
            state?.rest = nil
            dropOrphanCardio()
            persist()
            for set in persistedPending {
                await write(Endpoints.deleteWorkoutSet(sessionExerciseId: exerciseID, set.id), label: nil)
            }
            await enqueueAddExercise(replacement, orderIndex: e + 1)
        } else {
            state?.exercises[e] = replacement
            state?.currentExerciseID = replacement.id
            state?.rest = nil
            dropOrphanCardio()
            persist()
            await write(Endpoints.deleteSessionExercise(sessionId: sessionID, exerciseID), label: old.name)
            await enqueueAddExercise(replacement, orderIndex: e)
        }
        await sendOrder()
        await loadPrevious()
    }

    // MARK: Exercices

    /// Ajoute un exercice du catalogue (à la fin, ou juste après l'exercice courant).
    public func addExercise(_ exercise: Exercise, afterCurrent: Bool = false) async {
        guard state != nil else { return }
        let live = LiveExercise(id: LocalID().rawValue, exerciseId: exercise.id, name: exercise.displayName ?? "",
                                sets: Self.plannedSets(for: LiveExerciseKind(info: LiveExerciseInfo(exercise)), count: nil, reps: nil),
                                info: LiveExerciseInfo(exercise))
        var index = state?.exercises.count ?? 0
        if afterCurrent, let current = state?.currentExerciseID, let i = state?.index(ofExercise: current) { index = i + 1 }
        state?.exercises.insert(live, at: index)
        if state?.position == nil || state?.currentExerciseID == nil { state?.currentExerciseID = live.id }
        persist()
        await enqueueAddExercise(live, orderIndex: index)
        if index < (state?.exercises.count ?? 0) - 1 { await sendOrder() }
        await loadPrevious()
    }

    public func removeExercise(_ exerciseID: String) async {
        guard let e = state?.index(ofExercise: exerciseID) else { return }
        state?.exercises.remove(at: e)
        dropOrphanCardio()
        let alone = dissolveLoneGroups()
        if state?.currentExerciseID == exerciseID, let current = state {
            state?.currentExerciseID = current.position.map { current.exercises[$0.exerciseIndex].id } ?? current.exercises.first?.id
        }
        persist()
        await write(Endpoints.deleteSessionExercise(sessionId: sessionID, exerciseID), label: nil)
        await sendUngrouped(alone)
    }

    /// Passe à un autre exercice (choisi dans la liste).
    public func select(exerciseID: String) {
        guard state?.index(ofExercise: exerciseID) != nil else { return }
        state?.currentExerciseID = exerciseID
        state?.rest = nil
        persist()
    }

    /// Réordonne les exercices (mêmes conventions que `List.onMove`).
    public func moveExercises(from source: IndexSet, to destination: Int) async {
        guard var exercises = state?.exercises else { return }
        let moving = source.sorted().map { exercises[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { exercises.remove(at: index) }
        exercises.insert(contentsOf: moving, at: max(0, min(destination - before, exercises.count)))
        state?.exercises = exercises
        persist()
        await sendOrder()
    }

    /// Le groupe voulu, d'un coup : ces exercices (deux ou plus) et eux seuls, avec un seul repos après
    /// chaque tour. Les membres décochés du groupe de `exerciseID` en sortent ; moins de deux : plus de groupe.
    public func setSuperset(of exerciseID: String, members exerciseIDs: [String], restSec: Double?) async {
        guard let current = state, let e = current.index(ofExercise: exerciseID) else { return }
        let before = current.supersetMembers(of: e).map { current.exercises[$0].id }
        let kept = exerciseIDs.count > 1 ? exerciseIDs : []
        if before.count > 1 {
            for id in before where !kept.contains(id) { await removeFromSuperset(id) }
        }
        guard kept.count > 1 else { return }
        // Son groupe garde son nom ; un exercice pris à un autre groupe quitte seulement celui-ci.
        await link(kept, group: state?.exercises.first { $0.id == exerciseID }?.supersetGroup ?? Self.newGroup())
        if let restSec, let first = kept.first, let index = state?.index(ofExercise: first), state?.restSec(after: index) != restSec {
            await setRest(restSec, for: first)
        }
    }

    private static func newGroup() -> String { "ss-" + UUID().uuidString.prefix(8).lowercased() }

    /// Lie deux exercices (ou plus) en superset ; si l'un est déjà dans un groupe, les autres le rejoignent.
    public func makeSuperset(_ exerciseIDs: [String]) async {
        guard exerciseIDs.count > 1 else { return }
        let existing = exerciseIDs.compactMap { id in state?.exercises.first { $0.id == id }?.supersetGroup }.first
        await link(exerciseIDs, group: existing ?? Self.newGroup())
    }

    private func link(_ exerciseIDs: [String], group: String) async {
        for id in exerciseIDs {
            guard let e = state?.index(ofExercise: id) else { continue }
            state?.exercises[e].supersetGroup = group
        }
        // Les membres d'un superset se suivent dans la liste.
        if var exercises = state?.exercises, let first = exercises.firstIndex(where: { $0.supersetGroup == group }) {
            let members = exercises.filter { $0.supersetGroup == group }
            exercises.removeAll { $0.supersetGroup == group }
            exercises.insert(contentsOf: members, at: min(first, exercises.count))
            state?.exercises = exercises
        }
        // Un exercice pris à un autre groupe peut y laisser un membre seul.
        let alone = dissolveLoneGroups()
        persist()
        await sendUngrouped(alone)
        for id in exerciseIDs {
            await write(try? Endpoints.updateSessionExercise(sessionId: sessionID, id, SessionExercisePatch(supersetGroup: .some(group))), label: nil)
        }
        await sendOrder()
    }

    public func removeFromSuperset(_ exerciseID: String) async {
        guard let e = state?.index(ofExercise: exerciseID), let group = state?.exercises[e].supersetGroup else { return }
        state?.exercises[e].supersetGroup = nil
        // Un superset d'un seul exercice n'en est plus un.
        let alone = dissolveLoneGroups()
        persist()
        await sendUngrouped([exerciseID] + alone)
        // Sorti du milieu du groupe : il passe après, pour que les membres restants se suivent.
        if let exercises = state?.exercises, let last = exercises.lastIndex(where: { $0.supersetGroup == group }),
           let place = exercises.firstIndex(where: { $0.id == exerciseID }), place < last,
           exercises[..<place].contains(where: { $0.supersetGroup == group }) {
            await moveExercises(from: IndexSet(integer: place), to: last + 1)
        }
    }

    /// Défait les groupes réduits à un exercice ; rend les exercices concernés.
    private func dissolveLoneGroups() -> [String] {
        guard let exercises = state?.exercises else { return [] }
        let sizes = Dictionary(grouping: exercises.compactMap(\.supersetGroup)) { $0 }.mapValues(\.count)
        var touched: [String] = []
        for (index, exercise) in exercises.enumerated() {
            guard let group = exercise.supersetGroup, sizes[group] == 1 else { continue }
            state?.exercises[index].supersetGroup = nil
            touched.append(exercise.id)
        }
        return touched
    }

    private func sendUngrouped(_ exerciseIDs: [String]) async {
        for id in exerciseIDs {
            await write(try? Endpoints.updateSessionExercise(sessionId: sessionID, id, SessionExercisePatch(supersetGroup: .some(nil))), label: nil)
        }
    }

    /// Le repos après chaque série de l'exercice, ou après chaque tour de son groupe (un seul réglage pour tous).
    public func setRest(_ seconds: Double?, for exerciseID: String) async {
        guard let e = state?.index(ofExercise: exerciseID), let current = state else { return }
        let members = current.supersetMembers(of: e)
        for member in members { state?.exercises[member].restSec = seconds }
        persist()
        guard let seconds else { return }
        for member in members {
            await write(try? Endpoints.updateSessionExercise(sessionId: sessionID, current.exercises[member].id,
                                                             SessionExercisePatch(restSecDefault: seconds)), label: nil)
        }
    }

    /// Le repos qui suivra cet exercice (ou le tour de son groupe), repos par défaut compris.
    public func restSec(after exerciseID: String) -> Double {
        guard let current = state, let e = current.index(ofExercise: exerciseID) else { return defaultRestSec }
        return current.restSec(after: e) ?? defaultRestSec
    }

    // MARK: Repos et pause

    public func addRest(_ seconds: TimeInterval) {
        let now = context.now()
        // Un repos déjà fini (app suspendue, bouton de la notification) : « +30 s » repart de maintenant.
        if let rest = state?.rest, !rest.isOver(at: now) {
            state?.rest = rest.adjusted(by: seconds, now: now)
        } else if seconds > 0 {
            state?.rest = RestTimer(startedAt: now, endsAt: now.addingTimeInterval(seconds), totalSec: seconds)
        }
        if let rest = state?.rest, rest.isOver(at: now) { state?.rest = nil }
        persist()
    }

    /// « Relancer » : le même repos repart de sa durée de départ.
    public func restartRest() {
        guard let rest = state?.rest else { return }
        let now = context.now()
        state?.rest = RestTimer(startedAt: now, endsAt: now.addingTimeInterval(rest.total), totalSec: rest.total)
        persist()
    }

    public func skipRest() {
        guard state?.rest != nil else { return }
        state?.rest = nil
        persist()
    }

    /// Le repos est fini : on l'efface (appelé par l'écran quand le compte à rebours arrive à zéro).
    public func clearRestIfOver() {
        guard let rest = state?.rest, rest.isOver(at: context.now()) else { return }
        state?.rest = nil
        persist()
    }

    public func togglePause() async {
        guard let current = state else { return }
        let now = context.now()
        if let pausedAt = current.pausedAt {
            state?.pausedTotal += now.timeIntervalSince(pausedAt)
            state?.pausedAt = nil
            if let rest = current.rest { state?.rest = rest.adjusted(by: now.timeIntervalSince(pausedAt), now: now) }
            // La séance reprend : le chrono du cardio aussi, sauf s'il était déjà arrêté avant elle.
            if let cardio = current.cardio, let stopped = cardio.pausedAt, stopped >= pausedAt { resumeCardio(at: now) }
            persist()
            await write(try? Endpoints.resumeWorkoutSession(current.sessionId, WorkoutDeviceInput(deviceId: deviceId)), label: current.name)
        } else {
            state?.pausedAt = now
            if current.cardio?.isPaused == false { state?.cardio?.pausedAt = now }
            persist()
            await write(try? Endpoints.pauseWorkoutSession(current.sessionId, WorkoutDeviceInput(deviceId: deviceId)), label: current.name)
        }
    }

    public func rename(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state != nil, !trimmed.isEmpty else { return }
        state?.name = trimmed
        persist()
        await write(try? Endpoints.updateWorkoutSession(sessionID, WorkoutSessionPatch(name: trimmed)), label: trimmed)
    }

    // MARK: Cardio

    /// « Démarrer » (ou « Continuer le chrono ») sur un tour : le temps déjà noté est repris.
    public func startCardio(exerciseID: String, setID: String) async {
        guard let (e, s) = locate(exerciseID, setID), let set = state?.exercises[e].sets[s], !set.completed else { return }
        if state?.isPaused == true { await togglePause() }
        // Un seul chrono à la fois : l'autre tour garde son temps.
        if state?.cardio != nil, state?.cardio?.setID != setID { stopCardio() }
        let now = context.now()
        state?.cardio = CardioTimer(exerciseID: exerciseID, setID: setID, startedAt: now.addingTimeInterval(-(set.durationSec ?? 0)), goalSec: set.goalSec)
        state?.currentExerciseID = exerciseID
        state?.rest = nil
        persist()
    }

    public func toggleCardioPause() async {
        guard let cardio = state?.cardio else { return }
        if cardio.isPaused {
            // Toute la séance était en pause : elle reprend avec lui.
            if state?.isPaused == true { await togglePause() }
            if state?.cardio?.isPaused == true { resumeCardio(at: context.now()) }
        } else {
            state?.cardio?.pausedAt = context.now()
        }
        persist()
    }

    private func resumeCardio(at now: Date) {
        guard let pausedAt = state?.cardio?.pausedAt else { return }
        state?.cardio?.pausedTotal += now.timeIntervalSince(pausedAt)
        state?.cardio?.pausedAt = nil
    }

    /// « Terminé » : le temps du chrono remplit la durée du tour, à compléter puis valider.
    public func stopCardio() {
        guard let cardio = state?.cardio else { return }
        if let (e, s) = locate(cardio.exerciseID, cardio.setID) {
            state?.exercises[e].sets[s].durationSec = max(1, cardio.elapsed(at: context.now()).rounded())
        }
        state?.cardio = nil
        persist()
    }

    public func setCardioGoal(_ seconds: Double?, exerciseID: String, setID: String) {
        guard let (e, s) = locate(exerciseID, setID) else { return }
        let goal = seconds.flatMap { $0 > 0 ? $0 : nil }
        state?.exercises[e].sets[s].goalSec = goal
        if state?.cardio?.setID == setID { state?.cardio?.goalSec = goal }
        persist()
    }

    /// « Reprendre la dernière fois » : durée et distance de la dernière séance.
    public func applyPreviousCardio(exerciseID: String, setID: String) {
        guard let (e, s) = locate(exerciseID, setID), let previous = state?.exercises[e].previous?.cardio else { return }
        state?.exercises[e].sets[s].durationSec = previous.durationSec
        state?.exercises[e].sets[s].distanceKm = previous.distanceKm
        persist()
    }

    /// Un chrono dont le tour n'existe plus n'a rien à remplir.
    private func dropOrphanCardio() {
        guard let cardio = state?.cardio, locate(cardio.exerciseID, cardio.setID) == nil else { return }
        state?.cardio = nil
    }

    // MARK: Nom et notes

    /// Le nom et les notes de la séance, envoyés s'ils ont changé.
    public func saveInfo(name: String, notes: String) async {
        guard let current = state else { return }
        let newName = Self.trimmed(name, limit: 140), newNotes = Self.trimmed(notes, limit: 2_000)
        var patch = WorkoutSessionPatch()
        // Le serveur veut toujours un nom : un champ vidé garde l'ancien chez lui et redevient « à proposer » ici.
        if newName != current.name, let newName { patch.name = newName }
        if newNotes != current.notes { patch.notes = .some(newNotes) }
        state?.name = newName
        state?.notes = newNotes
        persist()
        guard patch != WorkoutSessionPatch() else { return }
        await write(try? Endpoints.updateWorkoutSession(sessionID, patch), label: newName ?? current.name)
    }

    /// La note d'un exercice (réglage, sensation, douleur).
    public func saveNotes(_ notes: String, for exerciseID: String) async {
        guard let e = state?.index(ofExercise: exerciseID) else { return }
        let text = Self.trimmed(notes, limit: 2_000)
        guard text != state?.exercises[e].notes else { return }
        state?.exercises[e].notes = text
        persist()
        await write(try? Endpoints.updateSessionExercise(sessionId: sessionID, exerciseID, SessionExercisePatch(notes: .some(text))), label: state?.exercises[e].name)
    }

    private static func trimmed(_ text: String, limit: Int) -> String? {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        return clean.isEmpty ? nil : clean
    }

    // MARK: Échauffement

    /// Ajoute les séries d'échauffement devant celles de l'exercice.
    public func addWarmup(_ steps: [WarmupStep], to exerciseID: String) {
        guard let e = state?.index(ofExercise: exerciseID), !steps.isEmpty,
              state?.exercises[e].sets.contains(where: { $0.setType == .warmup }) == false else { return }
        let sets = steps.map { LiveSet(weightKg: $0.weightKg, reps: $0.reps, setType: .warmup) }
        let place = state?.exercises[e].firstIncompleteIndex ?? 0
        state?.exercises[e].sets.insert(contentsOf: sets, at: place)
        persist()
    }

    // MARK: Fin

    /// Termine la séance avec tout ce que l'écran de fin a recueilli.
    ///
    /// L'ordre compte : `finish` remet la fin à « maintenant », les horaires partent donc après lui ; le partage en
    /// dernier, une fois la séance complète. Tout passe par la file : hors ligne, l'ensemble partira au retour du réseau.
    @discardableResult
    public func finish(_ completion: WorkoutCompletion) async -> String? {
        guard let current = state, current.completedSets > 0 else { return nil }
        let id = current.sessionId
        // Les séries jamais validées, et les exercices où rien n'a été fait, ne restent pas dans l'historique.
        for exercise in current.exercises {
            if exercise.completedSets == 0 {
                await write(Endpoints.deleteSessionExercise(sessionId: id, exercise.id), label: nil)
            } else {
                for set in exercise.sets where !set.completed && set.isPersisted {
                    await write(Endpoints.deleteWorkoutSet(sessionExerciseId: exercise.id, set.id), label: nil)
                }
            }
        }
        var info = WorkoutSessionPatch(name: completion.name)
        if completion.notes != current.notes { info.notes = .some(completion.notes) }
        if info != WorkoutSessionPatch() { await write(try? Endpoints.updateWorkoutSession(id, info), label: completion.name) }

        var done = current
        done.exercises = current.exercises.compactMap { exercise in
            var kept = exercise
            kept.sets.removeAll { !$0.completed }
            return kept.sets.isEmpty ? nil : kept
        }
        done.name = completion.name ?? current.name
        done.notes = completion.notes
        done.cardio = nil
        done.day = completion.day
        done.startedAt = completion.startedAt
        // Le bilan de l'écran verrouillé doit dire la durée enregistrée, pauses et corrections comprises.
        done.pausedAt = nil
        done.pausedTotal = max(0, context.now().timeIntervalSince(completion.startedAt) - completion.durationSec)
        state = done
        lastCompletion = completion
        let result = await finish(energy: completion.energy)
        await write(try? Endpoints.updateWorkoutSession(id, completion.timesPatch(draft: current.draftState, now: context.now())), label: completion.name)
        if completion.shares {
            await write(try? Endpoints.shareWorkout(sessionId: id, ShareWorkoutBody(visibility: .friends, note: completion.shareNote)), label: completion.name)
        }
        return result
    }

    /// Termine la séance. Rend l'identifiant (serveur ou local) pour le bilan.
    @discardableResult
    public func finish(energy: WorkoutEnergy? = nil) async -> String? {
        guard var current = state else { return nil }
        if let pausedAt = current.pausedAt {
            current.pausedTotal += context.now().timeIntervalSince(pausedAt)
            current.pausedAt = nil
        }
        current.rest = nil
        current.cardio = nil
        await write(try? Endpoints.finishWorkoutSession(current.sessionId, WorkoutFinishInput(deviceId: deviceId, energy: energy)),
                    label: current.name)
        lastFinished = current
        state = nil
        store.save(nil)
        phase = .finished(sessionId: current.sessionId)
        notify()
        return current.sessionId
    }

    /// Vrai si abandonner garde la séance (prévue, rien de fait) au lieu de la supprimer.
    public var abandonKeepsPlannedSession: Bool {
        guard let state else { return false }
        return state.wasPlanned == true && state.completedSets == 0
    }

    /// Abandonne la séance : supprimée, sauf une séance prévue où rien n'a été fait, qui redevient « prévue ».
    public func abandon() async {
        guard let current = state else { return }
        let keepsPlan = abandonKeepsPlannedSession
        state = nil
        store.save(nil)
        phase = .idle
        notify()
        if keepsPlan {
            await write(try? Endpoints.updateWorkoutSession(current.sessionId, WorkoutSessionPatch(status: .planned)), label: current.name)
        } else {
            await write(Endpoints.deleteWorkoutSession(current.sessionId), label: current.name)
        }
    }

    /// Oublie la séance terminée (après le bilan).
    public func reset() {
        guard state == nil else { return }
        phase = .idle
    }

    // MARK: Réconciliation

    /// Une fois en ligne : retire les exercices que le serveur aurait recopiés du jour de programme
    /// en plus de ceux ajoutés par l'iPhone (voir `LiveWorkoutAssumptions`).
    public func reconcileIfNeeded() async {
        guard let current = state, current.needsRoutineReconcile, let resolver,
              let serverSessionID = await resolver.readableID(current.sessionId) else { return }
        var ours = Set<String>()
        for exercise in current.exercises {
            guard let id = await resolver.readableID(exercise.id) else { return } // pas encore tout envoyé
            ours.insert(id)
        }
        guard let fresh: Fresh<WorkoutSessionEnvelope> = try? await context.reader.fetch(Endpoints.workoutSession(serverSessionID)),
              !fresh.isStale, let session = fresh.value.session else { return }
        for extra in session.exercises ?? [] where !ours.contains(extra.id) && !(extra.sets ?? []).contains(where: \.isCompleted) {
            await write(Endpoints.deleteSessionExercise(sessionId: current.sessionId, extra.id), label: extra.name)
        }
        state?.needsRoutineReconcile = false
        persist()
    }

    // MARK: Privé

    private var sessionID: String { state?.sessionId ?? "" }

    private func locate(_ exerciseID: String, _ setID: String) -> (Int, Int)? {
        guard let e = state?.index(ofExercise: exerciseID), let s = state?.exercises[e].sets.firstIndex(where: { $0.id == setID }) else { return nil }
        return (e, s)
    }

    private func enqueueAddExercise(_ exercise: LiveExercise, orderIndex: Int) async {
        guard let local = LocalID(rawValue: exercise.id) else { return }
        let input = SessionExerciseInput(exerciseId: exercise.exerciseId, orderIndex: orderIndex, targetSets: exercise.target?.sets ?? exercise.sets.count,
                                         restSecDefault: exercise.restSec, supersetGroup: .some(exercise.supersetGroup), notes: exercise.notes)
        await write(try? Endpoints.addSessionExercise(sessionId: sessionID, input), label: exercise.name,
                    produces: .init(localID: local, jsonPointer: WorkoutResponsePointers.sessionExercise))
    }

    private func sendOrder() async {
        guard let ids = state?.exercises.map(\.id), !ids.isEmpty else { return }
        await write(try? Endpoints.reorderSessionExercises(sessionId: sessionID, exerciseIds: ids), label: nil)
    }

    private func label(_ exerciseIndex: Int, _ set: LiveSet) -> String? {
        guard let name = state?.exercises[exerciseIndex].name, !name.isEmpty else { return nil }
        let weight = set.weightKg.map(WorkoutNumbers.weight) ?? "–"
        let reps = set.reps.map(String.init) ?? "–"
        return "\(name) · \(weight) × \(reps)"
    }

    private func write(_ request: APIRequest?, label: String?, produces: PendingWrite.Produces? = nil) async {
        guard let request else { return }
        do {
            try await context.writer.enqueue(request, label: label, produces: produces)
        } catch let error as APIError {
            lastWriteError = error
        } catch {
            lastWriteError = APIError(kind: .transport, detail: String(describing: error))
        }
    }

    private func persist() {
        store.save(state)
        notify()
    }

    private func notify() {
        onChange?(state)
    }
}
