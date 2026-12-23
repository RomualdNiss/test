import XCTest
@testable import FadioFeatures

/// « Avant de commencer », la suite des séries, l'alerte d'objectif et la carte de l'écran verrouillé.
@MainActor
final class WorkoutPreparationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_440_000)

    private let routine = #"""
    {"routine":{"id":"r1","name":"PPL","days":[{"id":"d1","name":"Push","exercises":[
      {"id":"re1","exerciseId":"bench","orderIndex":0,"targetSets":3,"repRangeMin":6,"repRangeMax":8,"restSecDefault":120,
       "exercise":{"id":"bench","name":"Développé couché","category":"strength","equipment":"barbell","primaryMuscles":["chest"]}},
      {"id":"re2","exerciseId":"incline","orderIndex":1,"targetSets":3,"repRangeMin":10,"repRangeMax":12,"restSecDefault":90,"supersetGroup":"g",
       "exercise":{"id":"incline","name":"Développé incliné","category":"strength","equipment":"dumbbell","primaryMuscles":["chest"]}},
      {"id":"re3","exerciseId":"lateral","orderIndex":2,"targetSets":3,"repRangeMin":12,"repRangeMax":15,"restSecDefault":90,"supersetGroup":"g",
       "exercise":{"id":"lateral","name":"Élévations latérales","category":"strength","equipment":"dumbbell","primaryMuscles":["shoulders"]}},
      {"id":"re4","exerciseId":"run","orderIndex":3,"targetSets":1,
       "exercise":{"id":"run","name":"Tapis de course","category":"cardio"}}]}]}}
    """#

    private func api() -> FakeAPI {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(routine))
        api.on(.get, "/workouts/progression/exercises/bench",
               .success(#"{"points":[{"sessionId":"s0","date":"2026-12-10","bestWeightKg":80,"bestReps":8,"sets":[{"weightKg":80,"reps":8}]}]}"#))
        api.on(.get, "/workouts/progression/exercises/incline",
               .success(#"{"points":[{"sessionId":"s0","date":"2026-12-10","bestWeightKg":22,"bestReps":10,"sets":[{"weightKg":22,"reps":10}]}]}"#))
        return api
    }

    private let start = WorkoutStart.routineDay(routineId: "r1", dayId: "d1", name: "Push")

    func testPreviewShowsWhatChangesAndTheEngineAppliesIt() async throws {
        let api = api(), writer = RecordingWriter()
        let context = makeContext(api: api, writer: writer, now: now)
        let preview = WorkoutPreviewModel(context: context, start: start)
        await preview.load()
        XCTAssertEqual(preview.phase, .ready)
        XCTAssertEqual(preview.name, "Push")
        XCTAssertEqual(preview.exercises.map(\.exerciseId), ["bench", "incline", "lateral", "run"])
        XCTAssertEqual(preview.increaseKg(of: preview.exercises[0]), 2.5, "haut de la fourchette : on alourdit")
        XCTAssertNil(preview.increaseKg(of: preview.exercises[1]), "même charge, une répétition de plus")
        XCTAssertEqual(preview.letter(of: preview.exercises[2]), "B")
        XCTAssertNil(preview.letter(of: preview.exercises[0]))
        XCTAssertEqual(preview.warmup?.steps.map(\.weightKg), [32.5, 50, 65])
        XCTAssertGreaterThan(preview.estimatedSec, 20 * 60)

        // Le tapis d'abord, les élévations retirées, le couché remplacé.
        preview.move(from: IndexSet(integer: 3), to: 0)
        preview.remove(preview.exercises[3].id)
        await preview.replace(preview.exercises[1].id, with: Exercise(id: "machine", name: "Développé machine", category: "strength"))
        XCTAssertNil(preview.warmup?.steps.first.flatMap { $0.weightKg > 40 ? $0 : nil }, "l'échauffement suit le premier exercice chargé")

        let engine = LiveWorkoutModel(context: context, store: MemoryLiveWorkoutStore(), deviceId: "iphone-test")
        engine.pendingPreparation = preview.preparation
        await engine.start(start)
        let exercises = try XCTUnwrap(engine.state?.exercises)
        XCTAssertEqual(exercises.map(\.exerciseId), ["run", "machine", "incline"])
        XCTAssertEqual(exercises[1].sets.count, 3)
        XCTAssertEqual(exercises[2].sets.map(\.weightKg), [22, 22, 22])
        XCTAssertEqual(exercises[2].sets.map(\.reps), [11, 11, 11])
        XCTAssertNil(exercises[2].supersetGroup, "seul de son superset, il n'en est plus un")
        XCTAssertNil(engine.pendingPreparation, "les choix ne servent qu'une fois")
        // Rien de superflu n'est envoyé : la séance, son départ, ses trois exercices.
        XCTAssertEqual(writer.writes.count, 5)
    }

    func testWarmupGoesInFrontOfTheChosenExercise() async throws {
        let context = makeContext(api: api(), now: now)
        let preview = WorkoutPreviewModel(context: context, start: start)
        await preview.load()
        preview.addsWarmup = true
        let engine = LiveWorkoutModel(context: context, store: MemoryLiveWorkoutStore())
        engine.pendingPreparation = preview.preparation
        await engine.start(start)
        let sets = try XCTUnwrap(engine.state?.exercises.first?.sets)
        XCTAssertEqual(sets.map(\.setType), [.warmup, .warmup, .warmup, .normal, .normal, .normal])
        XCTAssertEqual(sets.map(\.weightKg), [32.5, 50, 65, 82.5, 82.5, 82.5])
    }

    func testChangesOnAPlannedSessionAreSent() async throws {
        let api = FakeAPI(), writer = RecordingWriter()
        api.on(.get, "/workouts/sessions/s1", .success(#"""
        {"session":{"id":"s1","name":"Jambes","status":"planned","exercises":[
          {"id":"a","exerciseId":"squat","orderIndex":0,"targetSets":3,"exercise":{"id":"squat","name":"Squat","category":"strength"}},
          {"id":"b","exerciseId":"press","orderIndex":1,"targetSets":3,"exercise":{"id":"press","name":"Presse","category":"strength"}}]}}
        """#))
        let context = makeContext(api: api, writer: writer, now: now)
        let preview = WorkoutPreviewModel(context: context, start: .planned(sessionId: "s1"))
        await preview.load()
        preview.move(from: IndexSet(integer: 1), to: 0)
        preview.remove("a")
        let engine = LiveWorkoutModel(context: context, store: MemoryLiveWorkoutStore())
        engine.pendingPreparation = preview.preparation
        await engine.start(.planned(sessionId: "s1"))
        XCTAssertEqual(engine.state?.exercises.map(\.id), ["b"])
        XCTAssertTrue(writer.writes.contains { $0.request.method == .delete && $0.request.path.hasSuffix("/a") })
        XCTAssertEqual(engine.state?.wasPlanned, true)
    }

    func testASessionChangedElsewhereIsKept() async {
        let item = WorkoutPreparation.Item(sourceIndex: 0, sourceExerciseId: "bench", weightKg: 80)
        let other = [LiveExercise(id: "x", exerciseId: "squat", name: "Squat", sets: [LiveSet()])]
        XCTAssertEqual(WorkoutPreparation(items: [item]).applied(to: other).exercises, other)
    }

    // MARK: La suite des séries

    private func state(_ exercises: [LiveExercise], cardio: CardioTimer? = nil) -> LiveWorkoutState {
        LiveWorkoutState(sessionId: "s", name: nil, day: DayKey("2026-12-17")!, startedAt: now, exercises: exercises,
                         currentExerciseID: exercises.first?.id, cardio: cardio)
    }

    private func exercise(_ id: String, sets: Int, done: Int = 0, group: String? = nil, info: LiveExerciseInfo? = nil) -> LiveExercise {
        LiveExercise(id: id, exerciseId: id, name: id.uppercased(), supersetGroup: group,
                     sets: (0..<sets).map { LiveSet(id: "\(id)\($0)", weightKg: 20, reps: 10, completed: $0 < done) }, info: info)
    }

    func testUpcomingSetsFollowTheSuperset() async {
        let live = state([exercise("a", sets: 2, group: "g"), exercise("b", sets: 2, group: "g"), exercise("c", sets: 1)])
        XCTAssertEqual(live.upcomingSets(limit: 5).map(\.set.id), ["b0", "a1", "b1", "c0"])
        XCTAssertEqual(live.upcomingSets(limit: 2).map(\.setIndex), [0, 1])
        XCTAssertEqual(state([exercise("a", sets: 1, done: 1)]).upcomingSets(limit: 5), [])
    }

    func testTicksMixTheRoundsOfASuperset() async {
        let live = state([exercise("a", sets: 2, done: 1, group: "g"), exercise("b", sets: 2, group: "g"), exercise("c", sets: 1)])
        XCTAssertEqual(live.tickGroups.map(\.ticks), [[.done, .todo, .current, .todo], [.todo]])
    }

    func testLoadStepAndSlope() async {
        XCTAssertEqual(exercise("a", sets: 1).loadStepKg, 2.5)
        XCTAssertEqual(exercise("a", sets: 1, info: LiveExerciseInfo(equipment: "dumbbell")).loadStepKg, 2)
        XCTAssertTrue(exercise("tapis", sets: 1, info: LiveExerciseInfo(category: "cardio")).asksSlope)
        XCTAssertFalse(exercise("rameur", sets: 1, info: LiveExerciseInfo(category: "cardio")).asksSlope)
    }

    func testNextTimeOnlyProposesAProgress() async {
        var bench = exercise("bench", sets: 2, done: 2)
        bench.target = LiveTarget(sets: 2, repMin: 6, repMax: 10)
        let list = NextTimeSuggestion.list(state([bench, exercise("free", sets: 1, done: 1)]))
        XCTAssertEqual(list, [NextTimeSuggestion(exerciseId: "bench", name: "BENCH", weightKg: 22.5, reps: 6)])
    }

    // MARK: Objectif

    func testGoalAlert() async {
        func plan(_ timer: CardioTimer, isPaused: Bool = false) -> WorkoutAlertPlan {
            WorkoutAlertPlan(rest: nil, setID: "s", isTimed: true, isPaused: isPaused, previous: nil, cardio: timer, now: now)
        }
        var timer = CardioTimer(exerciseID: "run", setID: "s", startedAt: now.addingTimeInterval(-60), goalSec: 720)
        XCTAssertEqual(plan(timer).goal, now.addingTimeInterval(660))
        XCTAssertEqual(plan(timer).idle, now.addingTimeInterval(3 * 3_600), "pas de « séance oubliée » pendant une course")
        XCTAssertNil(plan(timer, isPaused: true).goal)
        timer.startedAt = now.addingTimeInterval(-800)
        XCTAssertNil(plan(timer).goal, "déjà atteint")
        timer.goalSec = nil
        XCTAssertNil(plan(timer).goal)
    }

    func testCardioCardUsesItsOwnClock() async {
        let run = exercise("run", sets: 1, info: LiveExerciseInfo(category: "cardio"))
        var timer = CardioTimer(exerciseID: "run", setID: "run0", startedAt: now.addingTimeInterval(-300), goalSec: 720)
        let texts = LiveSessionCard.Texts(detail: { _, _, _ in "série" }, next: { _, _ in "" }, allDone: "", defaultName: "",
                                          cardio: { $0.goalSec == nil ? "libre" : "objectif" })
        let card = LiveSessionCard(state: state([run], cardio: timer), now: now, texts: texts)
        XCTAssertEqual(card.detail, "objectif")
        XCTAssertNil(card.reps, "rien à valider sans déverrouiller")
        XCTAssertEqual(card.clockStart, now.addingTimeInterval(-300))
        XCTAssertEqual(card.cardio?.goalEndsAt, now.addingTimeInterval(420))
        timer.pausedAt = now
        let paused = LiveSessionCard(state: state([run], cardio: timer), now: now.addingTimeInterval(60), texts: texts)
        XCTAssertTrue(paused.isPaused)
        XCTAssertEqual(paused.pausedElapsed, 300)
        XCTAssertNil(paused.cardio?.goalEndsAt)
    }
}
