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
        XCTAssertFalse(state.needsRoutineReconcile)

        let addExercise = writer.writes.filter { $0.request.path == "/workouts/sessions/\(state.sessionId)/exercises" }
        XCTAssertEqual(addExercise.count, 3)
        XCTAssertEqual(addExercise[0].produces?.localID.rawValue, state.exercises[0].id)
        XCTAssertEqual(json(addExercise[0].request)["exerciseId"] as? String, "bench")
        XCTAssertNil(json(writer.writes[0].request)["sourceRoutineDayId"])
        XCTAssertEqual(state.sourceRoutineDayId, "d1")

        await engine.completeCurrentSet()
        let setWrite = try XCTUnwrap(writer.writes.last)
        XCTAssertEqual(setWrite.request.path, "/workouts/exercises/\(state.exercises[0].id)/sets")
        XCTAssertEqual(setWrite.produces?.jsonPointer, "/set/id")
        XCTAssertEqual(json(setWrite.request)["setIndex"] as? Int, 1)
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

    // MARK: Supersets et trisets

    /// Trois exercices A, B, C de trois séries, liés en triset.
    @MainActor
    private func makeTriset(writer: RecordingWriter = RecordingWriter(), clock: TestClock = TestClock()) async throws -> (LiveWorkoutModel, [String]) {
        let engine = makeEngine(writer: writer, clock: clock)
        await engine.start(.empty(name: nil))
        for id in ["a", "b", "c"] { await engine.addExercise(Exercise(id: id, name: id.uppercased())) }
        let ids = try XCTUnwrap(engine.state?.exercises.map(\.id))
        await engine.setSuperset(of: ids[0], members: ids, restSec: 75)
        return (engine, ids)
    }

    @MainActor
    func testTrisetRoundShowsWhatIsDoneCurrentAndNext() async throws {
        let (engine, _) = try await makeTriset()
        var round = try XCTUnwrap(engine.state?.round)
        XCTAssertEqual(round.number, 1)
        XCTAssertEqual(round.total, 3)
        XCTAssertEqual(round.memberCount, 3)
        XCTAssertEqual(round.rows.map(\.letter), ["A", "B", "C"])
        XCTAssertEqual(round.rows.map(\.progress), [.current, .upcoming, .upcoming])
        XCTAssertEqual(round.following?.letter, "B")

        await engine.completeCurrentSet()
        round = try XCTUnwrap(engine.state?.round)
        XCTAssertNil(engine.state?.rest)
        XCTAssertEqual(round.rows.map(\.progress), [.done, .current, .upcoming])

        await engine.completeCurrentSet()
        round = try XCTUnwrap(engine.state?.round)
        XCTAssertNil(round.following, "C est le dernier du tour")

        await engine.completeCurrentSet()
        round = try XCTUnwrap(engine.state?.round)
        XCTAssertEqual(engine.state?.rest?.duration, 75)
        XCTAssertEqual(round.number, 2)
        XCTAssertEqual(round.rows.map(\.progress), [.current, .upcoming, .upcoming])
    }

    @MainActor
    func testStartingTheRoundWithTheSecondExerciseStillChainsWithoutRest() async throws {
        let (engine, ids) = try await makeTriset()
        engine.select(exerciseID: ids[1])
        XCTAssertEqual(engine.state?.round?.following?.letter, "C")
        await engine.completeCurrentSet()
        await engine.completeCurrentSet()
        XCTAssertNil(engine.state?.rest, "A n'a pas encore fait ce tour")
        XCTAssertEqual(engine.current?.exercise.id, ids[0])
        await engine.completeCurrentSet()
        XCTAssertNotNil(engine.state?.rest)
        XCTAssertEqual(engine.current?.exercise.id, ids[0])
        XCTAssertEqual(engine.current?.setNumber, 2)
    }

    @MainActor
    func testCompleteWholeRoundSendsEachSetThenRestsOnce() async throws {
        let writer = RecordingWriter()
        let (engine, ids) = try await makeTriset(writer: writer)
        await engine.completeCurrentSet()
        let before = writer.writes.count
        await engine.completeCurrentRound()
        XCTAssertEqual(writer.writes[before...].map(\.request.path), ["/workouts/exercises/\(ids[1])/sets", "/workouts/exercises/\(ids[2])/sets"])
        XCTAssertEqual(engine.state?.completedSets, 3)
        XCTAssertEqual(engine.state?.rest?.duration, 75)
        XCTAssertEqual(engine.state?.round?.number, 2)

        await engine.completeCurrentRound()
        await engine.completeCurrentRound()
        XCTAssertNil(engine.current)
        XCTAssertNil(engine.state?.round)
        XCTAssertNil(engine.state?.rest)
    }

    @MainActor
    func testUnequalSetCountsFinishTheRemainingExerciseAlone() async throws {
        let (engine, ids) = try await makeTriset()
        engine.addSet(to: ids[0])
        for _ in 0..<3 { await engine.completeCurrentRound() }
        let round = try XCTUnwrap(engine.state?.round)
        XCTAssertEqual(round.number, 4)
        XCTAssertEqual(round.total, 4)
        XCTAssertEqual(round.rows.map(\.letter), ["A"])
        XCTAssertNil(round.following)
    }

    @MainActor
    func testGroupHasOneRestAndMembersCanBeEditedAtOnce() async throws {
        let writer = RecordingWriter()
        let (engine, ids) = try await makeTriset(writer: writer)
        XCTAssertEqual(engine.state?.exercises.map(\.restSec), [75, 75, 75])
        await engine.setRest(120, for: ids[1])
        XCTAssertEqual(engine.state?.exercises.map(\.restSec), [120, 120, 120])
        XCTAssertEqual(engine.restSec(after: ids[2]), 120)

        // B décoché : A et C se suivent, B passe après.
        await engine.setSuperset(of: ids[0], members: [ids[0], ids[2]], restSec: 120)
        XCTAssertEqual(engine.state?.exercises.map(\.exerciseId), ["a", "c", "b"])
        XCTAssertEqual(engine.state?.supersetLetter(of: ids[2]), "B")
        XCTAssertNil(engine.state?.supersetLetter(of: ids[1]))

        // Un seul coché : plus de groupe.
        await engine.setSuperset(of: ids[0], members: [ids[0]], restSec: nil)
        XCTAssertEqual(engine.state?.exercises.compactMap(\.supersetGroup), [])
        XCTAssertNil(engine.state?.round)
    }

    @MainActor
    func testTakingAnExerciseFromAnotherGroupLeavesNoLoneMember() async throws {
        let (engine, ids) = try await makeTriset()
        await engine.addExercise(Exercise(id: "d", name: "D"))
        let d = try XCTUnwrap(engine.state?.exercises.last?.id)
        await engine.removeFromSuperset(ids[2])
        await engine.setSuperset(of: d, members: [d, ids[1]], restSec: nil)
        XCTAssertFalse(engine.state?.isInSuperset(ids[0]) == true)
        XCTAssertNil(engine.state?.exercises.first { $0.id == ids[0] }?.supersetGroup)
        XCTAssertTrue(engine.state?.isInSuperset(d) == true)

        await engine.removeExercise(ids[1])
        XCTAssertNil(engine.state?.exercises.first { $0.id == d }?.supersetGroup)
    }

    func testProgramWithDifferentRestsUsesTheLongestForTheRound() {
        let state = LiveWorkoutState(sessionId: "s", name: nil, day: DayKey("2026-12-16")!, startedAt: Date(timeIntervalSince1970: 0), exercises: [
            LiveExercise(id: "1", exerciseId: "a", name: "A", restSec: 0, supersetGroup: "g"),
            LiveExercise(id: "2", exerciseId: "b", name: "B", restSec: 120, supersetGroup: "g"),
            LiveExercise(id: "3", exerciseId: "c", name: "C"),
        ])
        XCTAssertEqual(state.restSec(after: 0), 120)
        XCTAssertNil(state.restSec(after: 2))
    }

    func testClockAndVolumeIgnorePausesAndWarmups() {
        let start = Date(timeIntervalSince1970: 1000)
        var state = LiveWorkoutState(sessionId: "s", name: nil, day: DayKey("2026-12-16")!, startedAt: start, pausedTotal: 60, exercises: [
            LiveExercise(id: "1", exerciseId: "a", name: "A", sets: [
                LiveSet(weightKg: 40, reps: 10, setType: .warmup, completed: true),
                LiveSet(weightKg: 80, reps: 8, completed: true), LiveSet(weightKg: 80, reps: 8),
            ]),
        ])
        XCTAssertEqual(state.clockStart, start.addingTimeInterval(60))
        XCTAssertEqual(state.completedVolumeKg, 640)
        state.pausedAt = start.addingTimeInterval(300)
        XCTAssertNil(state.clockStart)
    }

    @MainActor
    func testAddingRestAfterItEndedStartsFromNow() async throws {
        let clock = TestClock()
        let (engine, _) = try await makeTriset(clock: clock)
        await engine.completeCurrentRound()
        clock.advance(75 + 40)
        engine.addRest(30)
        XCTAssertEqual(engine.state?.rest?.remaining(at: clock.now), 30)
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

    /// « Avant de commencer » donne déjà la dernière fois : les muscles doivent quand même arriver, même sans catalogue.
    @MainActor
    func testMusclesAreLoadedEvenWhenTheLastTimeIsKnown() async {
        let store = MemoryLiveWorkoutStore()
        store.save(LiveWorkoutState(sessionId: "s1", name: "Push", day: DayKey("2026-12-23")!, startedAt: Date(timeIntervalSince1970: 0),
                                    exercises: [LiveExercise(id: "e1", exerciseId: "ex1", name: "Dips", previous: LivePrevious(weightKg: 10, reps: 8),
                                                             sets: [LiveSet(weightKg: 12, reps: 8, completed: true)])]))
        let sender = StubSender()
        sender.respond("GET /workouts/progression/exercises/ex1", json: """
        {"exercise":{"id":"ex1","name":"Dips","category":"strength","primaryMuscles":["triceps"]},"points":[],"prs":[]}
        """)
        let engine = LiveWorkoutModel(context: .stub(sender), store: store)
        XCTAssertTrue(engine.restore())
        XCTAssertEqual(engine.state.map { MuscleFocus.shares($0) }, [])
        await engine.loadPrevious()
        XCTAssertEqual(engine.state?.exercises.first?.info?.primaryMuscles, ["triceps"])
        XCTAssertEqual(engine.state?.exercises.first?.previous?.weightKg, 10, "la dernière fois déjà connue reste")
        XCTAssertEqual(engine.state.map { MuscleFocus.shares($0).count }, 1)
    }

    /// La fin attend dans la file d'envoi : le serveur rend encore la séance prévue, sans ses séries faites.
    @MainActor
    func testSummaryIgnoresTheServerSessionUntilItIsFinished() async {
        let local = LiveWorkoutState(sessionId: "s1", name: "Push", day: DayKey("2026-12-23")!, startedAt: Date(timeIntervalSince1970: 0),
                                     exercises: [LiveExercise(id: "e1", exerciseId: "ex1", name: "Dips",
                                                              sets: [LiveSet(weightKg: 10, reps: 8, completed: true)])])
        for (status, waits) in [("in_progress", true), ("planned", true), ("completed", false)] {
            let sender = StubSender()
            sender.respond("GET /workouts/sessions/s1", json: #"{"session":{"id":"s1","name":"Push","status":"\#(status)","exercises":[]}}"#)
            let summary = WorkoutSummaryModel(context: .stub(sender), sessionId: "s1", local: local)
            await summary.load()
            XCTAssertEqual(summary.isWaitingForSync, waits, status)
            XCTAssertEqual(summary.session == nil, waits, status)
            if waits { XCTAssertEqual(summary.totals?.completedSets, 1, status) }
        }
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
    func testReconcileNeverDeletesUnrelatedExercises() async throws {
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
        XCTAssertFalse(writer.writes.contains { $0.request.method == .delete })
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
