import XCTest
@testable import FadioFeatures

/// Horloge modifiable pour les tests du repos.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_797_440_000)) { value = start }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value = value.addingTimeInterval(seconds) } }
}

@MainActor
private func makeEngine(api: FakeAPI = FakeAPI(), writer: RecordingWriter = RecordingWriter(), clock: TestClock = TestClock(),
                        store: MemoryLiveWorkoutStore = MemoryLiveWorkoutStore(), resolver: LocalIDResolving? = nil) -> LiveWorkoutModel {
    let paris = TimeZone(identifier: "Europe/Paris")!
    let context = FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache(), now: { clock.now }),
                               writer: writer, now: { clock.now }, timeZone: { paris })
    let engine = LiveWorkoutModel(context: context, store: store, resolver: resolver, deviceId: "iphone-test")
    engine.defaultRestSec = 90
    return engine
}

private let benchJSON = #"{"routine":{"id":"r1","name":"Push","days":[{"id":"d1","name":"Push A","dayIndex":0,"exercises":[{"id":"re1","exerciseId":"bench","name":"Développé couché","orderIndex":0,"targetSets":2,"repRangeMin":6,"repRangeMax":10,"restSecDefault":120},{"id":"re2","exerciseId":"fly","name":"Écarté poulie","orderIndex":1,"targetSets":2,"repRangeMin":12,"repRangeMax":15,"supersetGroup":"A"},{"id":"re3","exerciseId":"dips","name":"Dips","orderIndex":2,"targetSets":2,"supersetGroup":"A"}]}]}}"#

final class WorkoutLiveTests: XCTestCase {
    private func json(_ request: APIRequest) -> [String: Any] {
        guard let body = request.body, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
        return object
    }

    @MainActor
    func testEmptySessionIsCreatedOfflineWithLocalIDAndStarted() async throws {
        let writer = RecordingWriter()
        let store = MemoryLiveWorkoutStore()
        let engine = makeEngine(writer: writer, store: store)

        await engine.start(.empty(name: "Libre"))

        XCTAssertEqual(engine.phase, .active)
        let state = try XCTUnwrap(engine.state)
        XCTAssertNotNil(LocalID(rawValue: state.sessionId))
        XCTAssertEqual(writer.writes.count, 2)
        let create = writer.writes[0]
        XCTAssertEqual(create.request.path, "/workouts/sessions")
        XCTAssertEqual(create.produces?.localID.rawValue, state.sessionId)
        XCTAssertEqual(create.produces?.jsonPointer, "/session/id")
        XCTAssertEqual(json(create.request)["status"] as? String, "in_progress")
        XCTAssertEqual(json(create.request)["entryDate"] as? String, "2026-12-16")
        XCTAssertEqual(writer.writes[1].request.path, "/workouts/sessions/\(state.sessionId)/start")
        XCTAssertEqual(store.load(), state)
    }

    @MainActor
    func testRoutineDayChainsLocalIDsForExercisesAndSets() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(benchJSON))
        let writer = RecordingWriter()
        let engine = makeEngine(api: api, writer: writer)

        await engine.start(.routineDay(routineId: "r1", dayId: "d1", name: "Push A"))
        let state = try XCTUnwrap(engine.state)
        XCTAssertEqual(state.exercises.map(\.name), ["Développé couché", "Écarté poulie", "Dips"])
        XCTAssertEqual(state.exercises[0].sets.count, 2)
        XCTAssertEqual(state.exercises[0].sets.first?.reps, 6, "préremplit avec la borne basse de la cible")
        XCTAssertTrue(state.needsRoutineReconcile)

        let addExercise = writer.writes.filter { $0.request.path == "/workouts/sessions/\(state.sessionId)/exercises" }
        XCTAssertEqual(addExercise.count, 3)
        XCTAssertEqual(addExercise[0].produces?.localID.rawValue, state.exercises[0].id)
        XCTAssertEqual(json(addExercise[0].request)["exerciseId"] as? String, "bench")
        XCTAssertEqual(json(writer.writes[0].request)["sourceRoutineDayId"] as? String, "d1")

        await engine.completeCurrentSet()
        let setWrite = try XCTUnwrap(writer.writes.last)
        XCTAssertEqual(setWrite.request.path, "/workouts/exercises/\(state.exercises[0].id)/sets")
        XCTAssertEqual(setWrite.produces?.jsonPointer, "/set/id")
        XCTAssertEqual(json(setWrite.request)["completed"] as? Bool, true)
        XCTAssertEqual(engine.state?.exercises[0].sets[0].id, setWrite.produces?.localID.rawValue)
        XCTAssertTrue(engine.state?.exercises[0].sets[0].isPersisted == true)
    }

    @MainActor
    func testCompletingASetStartsRestWithExerciseRestAndPrefillsNextSet() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(benchJSON))
        let clock = TestClock()
        let engine = makeEngine(api: api, clock: clock)
        await engine.start(.routineDay(routineId: "r1", dayId: "d1", name: "Push A"))
        engine.adjustCurrentWeight(by: 80)
        engine.adjustCurrentReps(by: 2) // 6 → 8
        await engine.completeCurrentSet()

        let rest = try XCTUnwrap(engine.state?.rest)
        XCTAssertEqual(rest.duration, 120)
        XCTAssertEqual(rest.remaining(at: clock.now), 120)
        XCTAssertEqual(engine.current?.exercise.name, "Développé couché")
        XCTAssertEqual(engine.current?.setNumber, 2)
        XCTAssertEqual(engine.current?.set.weightKg, 80)

        engine.addRest(30)
        XCTAssertEqual(engine.state?.rest?.remaining(at: clock.now), 150)
        engine.addRest(-200)
        XCTAssertNil(engine.state?.rest, "raccourcir sous zéro termine le repos")

        engine.addRest(10)
        clock.advance(11)
        engine.clearRestIfOver()
        XCTAssertNil(engine.state?.rest)
        engine.addRest(60)
        engine.skipRest()
        XCTAssertNil(engine.state?.rest)
    }

    @MainActor
    func testSupersetAlternatesWithoutRestThenRestsAfterTheRound() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(benchJSON))
        let engine = makeEngine(api: api)
        await engine.start(.routineDay(routineId: "r1", dayId: "d1", name: "Push A"))
        await engine.completeCurrentSet()
        await engine.completeCurrentSet() // développé couché fini
        XCTAssertEqual(engine.current?.exercise.name, "Écarté poulie")

        await engine.completeCurrentSet()
        XCTAssertNil(engine.state?.rest, "pas de repos entre deux exercices du superset")
        XCTAssertEqual(engine.current?.exercise.name, "Dips")

        await engine.completeCurrentSet()
        XCTAssertNotNil(engine.state?.rest, "repos après le tour")
        XCTAssertEqual(engine.current?.exercise.name, "Écarté poulie")
        XCTAssertEqual(engine.current?.setNumber, 2)
    }

    @MainActor
    func testMakeSupersetGroupsMembersAndPatchesThem() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        await engine.start(.empty(name: nil))
        await engine.addExercise(Exercise(id: "a", name: "A"))
        await engine.addExercise(Exercise(id: "b", name: "B"))
        await engine.addExercise(Exercise(id: "c", name: "C"))
        let ids = try XCTUnwrap(engine.state?.exercises.map(\.id))

        await engine.makeSuperset([ids[0], ids[2]])
        XCTAssertEqual(engine.state?.exercises.map(\.exerciseId), ["a", "c", "b"])
        let patches = writer.writes.filter { $0.request.method == .patch }
        XCTAssertEqual(patches.count, 2)
        XCTAssertNotNil(json(patches[0].request)["supersetGroup"] as? String)
        XCTAssertEqual(writer.writes.last?.request.path.hasSuffix("/exercises/reorder"), true)

        await engine.removeFromSuperset(ids[0])
        XCTAssertNil(engine.state?.exercises.first { $0.id == ids[2] }?.supersetGroup, "un superset d'un seul exercice est défait")
        let last = try XCTUnwrap(writer.writes.last?.request.body)
        XCTAssertTrue(String(decoding: last, as: UTF8.self).contains(#""supersetGroup":null"#))
    }

    @MainActor
    func testRestartRestoresTheSessionFromDisk() async throws {
        let store = MemoryLiveWorkoutStore()
        let first = makeEngine(store: store)
        await first.start(.empty(name: "Jambes"))
        await first.addExercise(Exercise(id: "squat", name: "Squat"))
        first.adjustCurrentWeight(by: 100)
        first.adjustCurrentReps(by: 5)
        await first.completeCurrentSet()

        let writer = RecordingWriter()
        let second = makeEngine(writer: writer, store: store)
        XCTAssertTrue(second.restore())
        XCTAssertEqual(second.state, first.state)
        await second.start(.resume(sessionId: "autre"))
        XCTAssertEqual(second.state?.sessionId, first.state?.sessionId, "jamais deux séances à la fois")
        XCTAssertTrue(writer.writes.isEmpty, "reprendre la séance gardée n'écrit rien")
    }

    @MainActor
    func testPauseExcludesPausedTimeAndSendsPauseResume() async throws {
        let clock = TestClock()
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer, clock: clock)
        await engine.start(.empty(name: nil))
        clock.advance(600)
        await engine.togglePause()
        XCTAssertTrue(engine.state?.isPaused == true)
        clock.advance(300)
        XCTAssertEqual(engine.state?.elapsed(at: clock.now), 600)
        await engine.togglePause()
        clock.advance(60)
        XCTAssertEqual(engine.state?.elapsed(at: clock.now), 660)
        let paths = writer.writes.map(\.request.path).filter { $0.hasSuffix("/pause") || $0.hasSuffix("/resume") }
        XCTAssertEqual(paths.count, 2)
    }

    @MainActor
    func testFinishSendsFinishClearsDiskAndKeepsLocalSummary() async throws {
        let clock = TestClock()
        let store = MemoryLiveWorkoutStore()
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer, clock: clock, store: store)
        await engine.start(.empty(name: "Pull"))
        await engine.addExercise(Exercise(id: "row", name: "Rowing"))
        engine.adjustCurrentWeight(by: 60)
        engine.adjustCurrentReps(by: 10)
        await engine.completeCurrentSet()
        engine.adjustCurrentReps(by: -2) // série 2 : 60 × 8
        await engine.completeCurrentSet()
        clock.advance(1800)

        let id = await engine.finish()
        XCTAssertEqual(writer.writes.last?.request.path, "/workouts/sessions/\(id ?? "")/finish")
        XCTAssertNil(store.load())
        XCTAssertNil(engine.state)
        XCTAssertEqual(engine.phase, .finished(sessionId: id ?? ""))

        let totals = WorkoutTotals(state: try XCTUnwrap(engine.lastFinished))
        XCTAssertEqual(totals.completedSets, 2)
        XCTAssertEqual(totals.reps, 18)
        XCTAssertEqual(totals.volumeKg, 1080)
        let summary = WorkoutSummaryModel(context: .stub(), sessionId: id ?? "", local: engine.lastFinished)
        await summary.load()
        XCTAssertTrue(summary.isWaitingForSync)
        XCTAssertEqual(summary.duration(now: clock.now), 1800)
    }

    @MainActor
    func testAbandonDeletesTheSession() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        await engine.start(.empty(name: nil))
        let id = try XCTUnwrap(engine.state?.sessionId)
        await engine.abandon()
        XCTAssertNil(engine.state)
        XCTAssertEqual(writer.writes.last?.request.method, .delete)
        XCTAssertEqual(writer.writes.last?.request.path, "/workouts/sessions/\(id)")
    }

    @MainActor
    func testAbandoningAnUntouchedPlannedSessionKeepsThePlan() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/sessions/s9", .success(#"{"session":{"id":"s9","name":"Push","status":"planned","exercises":[{"id":"se1","exerciseId":"bench","name":"Développé couché","targetSets":2,"sets":[]}]}}"#))
        let writer = RecordingWriter()
        let engine = makeEngine(api: api, writer: writer)
        await engine.start(.planned(sessionId: "s9"))
        XCTAssertTrue(engine.abandonKeepsPlannedSession)

        await engine.abandon()
        let last = try XCTUnwrap(writer.writes.last?.request)
        XCTAssertEqual(last.method, .patch)
        XCTAssertEqual(last.path, "/workouts/sessions/s9")
        XCTAssertEqual(json(last)["status"] as? String, "planned")
        XCTAssertFalse(writer.writes.contains { $0.request.method == .delete })
    }

    @MainActor
    func testAbandoningAPlannedSessionWithWorkDoneDeletesIt() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/sessions/s9", .success(#"{"session":{"id":"s9","name":"Push","status":"planned","exercises":[{"id":"se1","exerciseId":"bench","name":"Développé couché","targetSets":2,"sets":[]}]}}"#))
        let writer = RecordingWriter()
        let engine = makeEngine(api: api, writer: writer)
        await engine.start(.planned(sessionId: "s9"))
        await engine.completeCurrentSet()
        XCTAssertFalse(engine.abandonKeepsPlannedSession)

        await engine.abandon()
        XCTAssertEqual(writer.writes.last?.request.method, .delete)
        XCTAssertEqual(writer.writes.last?.request.path, "/workouts/sessions/s9")
    }

    func testStateSavedBeforeWasPlannedExistedStillDecodes() throws {
        let saved = #"{"sessionId":"s1","day":"2026-12-16","startedAt":1797440000,"pausedTotal":0,"exercises":[],"needsRoutineReconcile":false}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let state = try decoder.decode(LiveWorkoutState.self, from: Data(saved.utf8))
        XCTAssertNil(state.wasPlanned)
    }

    @MainActor
    func testPrefillFromLastPerformance() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/progression/exercises/squat",
               .success(#"{"points":[{"date":"2026-12-01","bestReps":5,"bestWeightKg":100},{"date":"2026-12-10","bestReps":6,"bestWeightKg":102.5}]}"#))
        let engine = makeEngine(api: api)
        await engine.start(.empty(name: nil))
        await engine.addExercise(Exercise(id: "squat", name: "Squat"))

        let exercise = try XCTUnwrap(engine.state?.exercises.first)
        XCTAssertEqual(exercise.previous?.weightKg, 102.5)
        XCTAssertEqual(exercise.previous?.reps, 6)
        XCTAssertEqual(exercise.sets.map(\.weightKg), [102.5, 102.5, 102.5])
        XCTAssertEqual(exercise.sets.map(\.reps), [6, 6, 6])
    }

    @MainActor
    func testPlannedSessionAdoptsServerSetsAndPatchesExistingOnes() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/sessions/s9", .success(#"{"session":{"id":"s9","name":"Push","status":"planned","entryDate":"2026-12-16","exercises":[{"id":"se1","exerciseId":"bench","name":"Développé couché","targetSets":3,"sets":[{"id":"x1","setIndex":0,"reps":8,"weightKg":80,"completed":false}]}]}}"#))
        let writer = RecordingWriter()
        let engine = makeEngine(api: api, writer: writer)
        await engine.start(.planned(sessionId: "s9"))

        let state = try XCTUnwrap(engine.state)
        XCTAssertEqual(state.sessionId, "s9")
        XCTAssertEqual(state.exercises[0].sets.count, 3)
        XCTAssertEqual(state.exercises[0].sets[1].weightKg, 80, "séries prévues complétées depuis la dernière connue")
        XCTAssertEqual(writer.writes.first?.request.path, "/workouts/sessions/s9/start")

        await engine.completeCurrentSet()
        XCTAssertEqual(writer.writes.last?.request.method, .patch)
        XCTAssertEqual(writer.writes.last?.request.path, "/workouts/exercises/se1/sets/x1")

        await engine.uncomplete(exerciseID: "se1", setID: "x1")
        XCTAssertEqual(json(try XCTUnwrap(writer.writes.last).request)["completed"] as? Bool, false)
    }

    @MainActor
    func testReconcileRemovesServerCopiesOfRoutineExercises() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(benchJSON))
        let writer = RecordingWriter()
        let resolved = ResolvedIDs()
        let engine = makeEngine(api: api, writer: writer, resolver: resolved)
        await engine.start(.routineDay(routineId: "r1", dayId: "d1", name: "Push A"))
        let state = try XCTUnwrap(engine.state)
        resolved.map[state.sessionId] = "srv"
        for (i, exercise) in state.exercises.enumerated() { resolved.map[exercise.id] = "mine\(i)" }
        api.on(.get, "/workouts/sessions/srv", .success(#"{"session":{"id":"srv","exercises":[{"id":"mine0"},{"id":"mine1"},{"id":"mine2"},{"id":"copy1","name":"Copie","sets":[]}]}}"#))

        await engine.reconcileIfNeeded()
        XCTAssertEqual(writer.writes.last?.request.method, .delete)
        XCTAssertEqual(writer.writes.last?.request.path, "/workouts/sessions/\(state.sessionId)/exercises/copy1")
        XCTAssertFalse(engine.state?.needsRoutineReconcile ?? true)
    }

    @MainActor
    func testMoveExercisesFollowsListConventions() async throws {
        let engine = makeEngine()
        await engine.start(.empty(name: nil))
        for id in ["a", "b", "c", "d"] { await engine.addExercise(Exercise(id: id, name: id)) }
        await engine.moveExercises(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(engine.state?.exercises.map(\.exerciseId), ["b", "c", "a", "d"])
        await engine.moveExercises(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(engine.state?.exercises.map(\.exerciseId), ["d", "b", "c", "a"])
    }

    @MainActor
    func testUpcomingShowsTheNextSet() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(benchJSON))
        let engine = makeEngine(api: api)
        await engine.start(.routineDay(routineId: "r1", dayId: "d1", name: "Push A"))
        XCTAssertEqual(engine.upcoming?.exercise.name, "Développé couché")
        await engine.completeCurrentSet()
        XCTAssertEqual(engine.upcoming?.exercise.name, "Écarté poulie")
    }

    func testRestTimerNeverEndsInThePast() {
        let now = Date(timeIntervalSince1970: 100)
        let rest = RestTimer(startedAt: now, endsAt: now.addingTimeInterval(60))
        XCTAssertEqual(rest.adjusted(by: -120, now: now).endsAt, now)
        XCTAssertEqual(rest.adjusted(by: 30, now: now).remaining(at: now), 90)
    }

    func testFileStoreRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-live-\(UUID().uuidString).json")
        let store = FileLiveWorkoutStore(url: url)
        let state = LiveWorkoutState(sessionId: "s1", name: "Push", day: DayKey("2026-12-16")!, startedAt: Date(timeIntervalSince1970: 1000),
                                     exercises: [LiveExercise(id: "e1", exerciseId: "bench", name: "Bench", sets: [LiveSet(weightKg: 80, reps: 8)])],
                                     rest: RestTimer(startedAt: Date(timeIntervalSince1970: 1000), endsAt: Date(timeIntervalSince1970: 1090)))
        store.save(state)
        XCTAssertEqual(FileLiveWorkoutStore(url: url).load(), state)
        store.save(nil)
        XCTAssertNil(store.load())
    }

    func testWeightTextIsLanguageNeutral() {
        XCTAssertEqual(WorkoutNumbers.weight(80), "80")
        XCTAssertEqual(WorkoutNumbers.weight(82.5), "82.5")
        XCTAssertEqual(WorkoutNumbers.weight(7.25), "7.25")
    }
}

final class ResolvedIDs: LocalIDResolving, @unchecked Sendable {
    var map: [String: String] = [:]
    func serverID(for localID: LocalID) async -> String? { map[localID.rawValue] }
}
