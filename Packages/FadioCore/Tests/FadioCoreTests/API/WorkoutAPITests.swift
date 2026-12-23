import XCTest
@testable import FadioCore

final class WorkoutAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private func day(_ text: String) throws -> DayKey { try XCTUnwrap(DayKey(text)) }

    // MARK: Modèles

    func testCatalogAndNestedExerciseNames() throws {
        let catalog = try decode(Exercise.self, #"{"id":"e","primaryMuscles":["legs"],"isGlobal":false,"isArchived":true}"#)
        XCTAssertEqual(catalog.primaryMuscle, "legs")
        XCTAssertEqual(catalog.isCustom, true)
        XCTAssertTrue(catalog.isArchived)
        let session = try decode(SessionExercise.self, #"{"id":"s","exercise":{"id":"e","name":"Squat"}}"#)
        XCTAssertEqual(session.name, "Squat")
        let routine = try decode(RoutineExercise.self, #"{"id":"r","customName":"Presse"}"#)
        XCTAssertEqual(routine.displayName, "Presse")
    }

    func testSessionPageFromDocumentation() throws {
        let page = try decode(WorkoutSessionPage.self, #"{"sessions":[{"id":"uuid","name":"Push","entryDate":"2026-12-15","status":"completed","durationSec":3900,"exerciseCount":6,"energy":{"activeCalories":380}}],"hasMore":true,"nextCursor":"eyJ…"}"#)
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.nextCursor, "eyJ…")
        let push = try XCTUnwrap(page.sessions.first)
        XCTAssertEqual(push.statusValue, .completed)
        XCTAssertEqual(push.entryDay, try day("2026-12-15"))
        XCTAssertEqual(push.durationSec, 3900)
        XCTAssertEqual(push.exerciseCount, 6)
        XCTAssertEqual(push.energy?.activeCalories, 380)
        XCTAssertNil(push.energy?.intensityValue)
    }

    func testSessionPageShapes() throws {
        let noFlag = try decode(WorkoutSessionPage.self, #"{"sessions":[],"nextCursor":"c"}"#)
        XCTAssertTrue(noFlag.hasMore, "Sans hasMore, un curseur veut dire qu'il y a une suite")
        XCTAssertFalse(try decode(WorkoutSessionPage.self, "{}").hasMore)

        let bare = try decode(WorkoutSessionPage.self, #"[{"id":"a"},{"nope":1},{"id":2}]"#)
        XCTAssertEqual(bare.sessions.map(\.id), ["a", "2"])
        XCTAssertFalse(bare.hasMore)

        let mixed = try decode(WorkoutSessionPage.self, #"{"sessions":[{"id":"a","status":"archivée"},{"sans":"id"}],"hasMore":false}"#)
        XCTAssertEqual(mixed.sessions.map(\.id), ["a"])
        XCTAssertNil(mixed.sessions[0].statusValue)
    }

    func testFullSessionFromDocumentation() throws {
        let envelope = try decode(WorkoutSessionEnvelope.self, #"{"session":{"id":"uuid","status":"in_progress","exercises":[{"id":"uuid","exerciseId":"uuid","name":"Développé couché","restSecDefault":120,"supersetGroup":null,"sets":[{"id":"uuid","setIndex":0,"reps":8,"weightKg":80,"completed":true}]}]}}"#)
        let session = try XCTUnwrap(envelope.session)
        XCTAssertEqual(session.statusValue, .inProgress)
        let bench = try XCTUnwrap(session.sortedExercises.first)
        XCTAssertEqual(bench.name, "Développé couché")
        XCTAssertEqual(bench.restSecDefault, 120)
        XCTAssertNil(bench.supersetGroup)
        let set = try XCTUnwrap(bench.sortedSets.first)
        XCTAssertEqual(set.reps, 8)
        XCTAssertEqual(set.weightKg, 80)
        XCTAssertTrue(set.isCompleted)
        XCTAssertEqual(set.setTypeValue, .normal)
    }

    func testSessionEnvelopeAcceptsEmptyObject() throws {
        XCTAssertNil(try decode(WorkoutSessionEnvelope.self, #"{"session":{}}"#).session)
    }

    func testSetDecodesEveryFieldAndOldFlags() throws {
        let set = try decode(WorkoutSet.self, #"{"id":5,"setIndex":2,"reps":10,"weightKg":62.5,"rpe":8.5,"rir":1,"restSec":90,"setType":"amrap","completed":false,"durationSec":30,"distanceKm":0.4,"tempo":"3-1-1","partialReps":2,"isWarmup":false,"isDropSet":false,"isFailure":true,"avgHr":140,"maxHr":171,"caloriesBurned":12.5,"steps":40,"elevationGainM":3,"avgInclinePct":1.5,"loggedAt":"2026-12-16T17:30:00Z"}"#)
        XCTAssertEqual(set.id, "5")
        XCTAssertEqual(set.setIndex, 2)
        XCTAssertEqual(set.rpe, 8.5)
        XCTAssertEqual(set.rir, 1)
        XCTAssertEqual(set.restSec, 90)
        XCTAssertEqual(set.setTypeValue, .amrap, "setType l'emporte sur les drapeaux")
        XCTAssertFalse(set.isCompleted)
        XCTAssertEqual(set.durationSec, 30)
        XCTAssertEqual(set.distanceKm, 0.4)
        XCTAssertEqual(set.tempo, "3-1-1")
        XCTAssertEqual(set.partialReps, 2)
        XCTAssertEqual(set.isFailure, true)
        XCTAssertEqual(set.avgHr, 140)
        XCTAssertEqual(set.maxHr, 171)
        XCTAssertEqual(set.caloriesBurned, 12.5)
        XCTAssertEqual(set.steps, 40)
        XCTAssertEqual(set.elevationGainM, 3)
        XCTAssertEqual(set.avgInclinePct, 1.5)
        XCTAssertEqual(set.loggedAt, "2026-12-16T17:30:00Z")

        XCTAssertEqual(try decode(WorkoutSet.self, #"{"id":"a","isWarmup":true}"#).setTypeValue, .warmup)
        XCTAssertEqual(try decode(WorkoutSet.self, #"{"id":"a","isDropSet":true}"#).setTypeValue, .drop)
        XCTAssertEqual(try decode(WorkoutSet.self, #"{"id":"a","setType":"inconnu","isFailure":true}"#).setTypeValue, .failure)
        XCTAssertEqual(try decode(WorkoutSet.self, #"{"id":"a","reps":"huit"}"#).reps, nil)
    }

    func testSessionSortsExercisesAndSets() throws {
        let session = try decode(WorkoutSession.self, #"""
        {"id":"s","exercises":[
          {"id":"x2","orderIndex":1,"sets":[{"id":"b","setIndex":1},{"id":"c"},{"id":"a","setIndex":0}]},
          {"id":"x0"},
          {"id":"x1","orderIndex":0}
        ]}
        """#)
        XCTAssertEqual(session.sortedExercises.map(\.id), ["x1", "x2", "x0"])
        XCTAssertEqual(session.sortedExercises[1].sortedSets.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(WorkoutSession(id: "vide").sortedExercises, [])
    }

    func testLiveStateFromDocumentationAndFlat() throws {
        let live = try decode(LiveSessionState.self, #"{"live":{"session":{},"active":true,"paused":false,"startedAt":"2026-12-16T17:02:00.000Z","elapsedSec":1260,"state":{},"lastEventAt":"2026-12-16T17:22:41.000Z"}}"#)
        XCTAssertTrue(live.isActive)
        XCTAssertFalse(live.isPaused)
        XCTAssertNil(live.session)
        XCTAssertEqual(live.elapsedSec, 1260)
        XCTAssertEqual(live.startedAt, "2026-12-16T17:02:00.000Z")
        XCTAssertEqual(live.lastEventAt, "2026-12-16T17:22:41.000Z")
        XCTAssertNotNil(live.state)

        let flat = try decode(LiveSessionState.self, #"{"session":{"id":"s1"},"active":true,"paused":true,"deviceId":"iphone-1"}"#)
        XCTAssertEqual(flat.session?.id, "s1")
        XCTAssertTrue(flat.isPaused)
        XCTAssertEqual(flat.deviceId, "iphone-1")
    }

    // MARK: Routes des séances

    func testSessionListQuery() throws {
        let plain = Endpoints.workoutSessions()
        XCTAssertEqual(plain.method, .get)
        XCTAssertEqual(plain.path, "/workouts/sessions")
        XCTAssertEqual(plain.query, ["view": "summary"])

        let query = WorkoutSessionQuery(view: .full, status: .inProgress, date: try day("2026-12-16"), from: try day("2026-12-01"),
                                        to: try day("2026-12-31"), limit: 500, cursor: "c1")
        XCTAssertEqual(Endpoints.workoutSessions(query).query, ["view": "full", "status": "in_progress", "date": "2026-12-16",
                                                                "from": "2026-12-01", "to": "2026-12-31", "limit": "100", "cursor": "c1"])
        XCTAssertEqual(WorkoutSessionQuery(view: nil, limit: 0).items, ["limit": "1"])
        XCTAssertEqual(WorkoutSessionQuery().next(cursor: "c2").items, ["view": "summary", "cursor": "c2"])
    }

    func testSessionCrudRoutes() throws {
        let create = try Endpoints.createWorkoutSession(WorkoutSessionInput(name: "Push", entryDate: try day("2026-12-16"), status: .inProgress,
                                                                             sourceRoutineId: "uuid", sourceRoutineDayId: "uuid", clientMutationId: "uuid"))
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/workouts/sessions")
        XCTAssertNotNil(create.idempotencyKey)
        XCTAssertEqual(body(create), #"{"clientMutationId":"uuid","entryDate":"2026-12-16","name":"Push","sourceRoutineDayId":"uuid","sourceRoutineId":"uuid","status":"in_progress"}"#)

        let read = Endpoints.workoutSession("s1")
        XCTAssertEqual(read.method, .get)
        XCTAssertEqual(read.path, "/workouts/sessions/s1")

        let patch = try Endpoints.updateWorkoutSession("s1", WorkoutSessionPatch(notes: "Bonne séance", clientUpdatedAt: "2026-12-16T18:00:00Z"))
        XCTAssertEqual(patch.method, .patch)
        XCTAssertEqual(patch.path, "/workouts/sessions/s1")
        XCTAssertEqual(body(patch), #"{"clientUpdatedAt":"2026-12-16T18:00:00Z","notes":"Bonne séance"}"#)

        let delete = Endpoints.deleteWorkoutSession("s1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/sessions/s1")
        XCTAssertNil(delete.body)
    }

    func testLiveRoutes() throws {
        let live = Endpoints.liveWorkoutSession("s1")
        XCTAssertEqual(live.method, .get)
        XCTAssertEqual(live.path, "/workouts/sessions/s1/live")

        let start = try Endpoints.startWorkoutSession("s1", WorkoutDeviceInput(deviceId: "iphone-1"))
        XCTAssertEqual(start.method, .post)
        XCTAssertEqual(start.path, "/workouts/sessions/s1/start")
        XCTAssertEqual(body(start), #"{"deviceId":"iphone-1"}"#)

        XCTAssertEqual(try Endpoints.pauseWorkoutSession("s1").path, "/workouts/sessions/s1/pause")
        XCTAssertEqual(body(try Endpoints.pauseWorkoutSession("s1")), "{}")
        XCTAssertEqual(try Endpoints.resumeWorkoutSession("s1").path, "/workouts/sessions/s1/resume")

        let finish = try Endpoints.finishWorkoutSession("s1", WorkoutFinishInput(deviceId: "iphone-1", energy: WorkoutEnergy(activeCalories: 380, intensity: .moderate)))
        XCTAssertEqual(finish.method, .post)
        XCTAssertEqual(finish.path, "/workouts/sessions/s1/finish")
        XCTAssertEqual(body(finish), #"{"deviceId":"iphone-1","energy":{"activeCalories":380,"intensity":"moderate"}}"#)

        let energy = try Endpoints.updateWorkoutEnergy("s1", WorkoutEnergy(activeCalories: 420, intensity: .high, source: .manual, sessionSteps: 1200))
        XCTAssertEqual(energy.method, .patch)
        XCTAssertEqual(energy.path, "/workouts/sessions/s1/energy")
        XCTAssertEqual(body(energy), #"{"activeCalories":420,"intensity":"high","sessionSteps":1200,"source":"manual"}"#)
    }

    func testSessionExerciseRoutes() throws {
        let add = try Endpoints.addSessionExercise(sessionId: "s1", SessionExerciseInput(exerciseId: "uuid", orderIndex: 3, targetSets: 3, restSecDefault: 90, supersetGroup: .some(nil)))
        XCTAssertEqual(add.method, .post)
        XCTAssertEqual(add.path, "/workouts/sessions/s1/exercises")
        XCTAssertEqual(body(add), #"{"exerciseId":"uuid","orderIndex":3,"restSecDefault":90,"supersetGroup":null,"targetSets":3}"#)

        let reorder = try Endpoints.reorderSessionExercises(sessionId: "s1", exerciseIds: ["uuid-1", "uuid-3", "uuid-2"])
        XCTAssertEqual(reorder.method, .post)
        XCTAssertEqual(reorder.path, "/workouts/sessions/s1/exercises/reorder")
        XCTAssertEqual(body(reorder), #"{"exerciseIds":["uuid-1","uuid-3","uuid-2"]}"#)

        let superset = try Endpoints.updateSessionExercise(sessionId: "s1", "x1", SessionExercisePatch(restSecDefault: 15, supersetGroup: "A"))
        XCTAssertEqual(superset.method, .patch)
        XCTAssertEqual(superset.path, "/workouts/sessions/s1/exercises/x1")
        XCTAssertEqual(body(superset), #"{"restSecDefault":15,"supersetGroup":"A"}"#)
        XCTAssertEqual(body(try Endpoints.updateSessionExercise(sessionId: "s1", "x1", SessionExercisePatch(supersetGroup: .some(nil)))), #"{"supersetGroup":null}"#)
        XCTAssertEqual(body(try Endpoints.updateSessionExercise(sessionId: "s1", "x1", SessionExercisePatch(notes: "prise large"))), #"{"notes":"prise large"}"#)

        let delete = Endpoints.deleteSessionExercise(sessionId: "s1", "x1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/sessions/s1/exercises/x1")
    }

    func testSetRoutes() throws {
        let add = try Endpoints.addWorkoutSet(sessionExerciseId: "x1", SetInput(setIndex: 0, reps: 8, weightKg: 80, rpe: 8, restSec: 120, setType: .normal, completed: true, clientMutationId: "uuid"))
        XCTAssertEqual(add.method, .post)
        XCTAssertEqual(add.path, "/workouts/exercises/x1/sets")
        XCTAssertEqual(body(add), #"{"clientMutationId":"uuid","completed":true,"reps":8,"restSec":120,"rpe":8,"setIndex":0,"setType":"normal","weightKg":80}"#)

        let validate = try Endpoints.updateWorkoutSet(sessionExerciseId: "x1", "set1", SetInput(completed: true, clientUpdatedAt: "2026-12-16T17:40:00Z"))
        XCTAssertEqual(validate.method, .patch)
        XCTAssertEqual(validate.path, "/workouts/exercises/x1/sets/set1")
        XCTAssertEqual(body(validate), #"{"clientUpdatedAt":"2026-12-16T17:40:00Z","completed":true}"#)

        let delete = Endpoints.deleteWorkoutSet(sessionExerciseId: "x1", "set1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/exercises/x1/sets/set1")
    }

    func testSetInputSendsOnlySetFields() throws {
        XCTAssertEqual(String(decoding: try JSONCoding.encoder.encode(SetInput()), as: UTF8.self), "{}")
        let cardio = SetInput(durationSec: 600, distanceKm: 2.5, avgHr: 150, caloriesBurned: 90, steps: 3000, elevationGainM: 20, avgInclinePct: 4)
        XCTAssertEqual(String(decoding: try JSONCoding.encoder.encode(cardio), as: UTF8.self),
                       #"{"avgHr":150,"avgInclinePct":4,"caloriesBurned":90,"distanceKm":2.5,"durationSec":600,"elevationGainM":20,"steps":3000}"#)
    }

    func testClearingASetFieldSendsNull() throws {
        let request = try Endpoints.updateWorkoutSet(sessionExerciseId: "x1", "s1", SetInput(durationSec: 600), clearing: ["distanceKm", "rpe"])
        XCTAssertEqual(request.path, "/workouts/exercises/x1/sets/s1")
        XCTAssertEqual(body(request), #"{"distanceKm":null,"durationSec":600,"rpe":null}"#)
    }

    func testSessionPatchSendsTimesAndClearsNotes() throws {
        let patch = WorkoutSessionPatch(notes: .some(nil), startedAt: "a", endedAt: "b", draftState: .object(["manualDurationSec": .number(60)]))
        XCTAssertEqual(body(try Endpoints.updateWorkoutSession("s1", patch)),
                       #"{"draftState":{"manualDurationSec":60},"endedAt":"b","notes":null,"startedAt":"a"}"#)
    }

    func testEnergyReadsIntensityFromDetails() throws {
        let energy = try JSONCoding.decoder.decode(WorkoutEnergy.self, from: Data(#"{"activeCalories":300,"source":"automatic","sessionSteps":null,"details":{"intensity":"sustained","met":6}}"#.utf8))
        XCTAssertEqual(energy.intensityValue, .sustained)
        XCTAssertEqual(energy.sourceValue, .automatic)
        XCTAssertEqual(energy.details?["met"]?.numberValue, 6)
        XCTAssertEqual(WorkoutIntensity(server: "hard"), .high)
    }

    func testCommitFromDocumentation() throws {
        let input = WorkoutCommitInput(localSessionId: "local-123", exercises: [
            .init(exerciseId: "uuid", sets: [SetInput(reps: 10, weightKg: 60, completed: true)])
        ])
        let request = try Endpoints.commitWorkoutSession(input)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/workouts/sessions/commit")
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(body(request), #"{"exercises":[{"exerciseId":"uuid","sets":[{"completed":true,"reps":10,"weightKg":60}]}],"localSessionId":"local-123","sessionId":null}"#)
    }

    func testCommitWithEverything() throws {
        let input = WorkoutCommitInput(localSessionId: "l", sessionId: "s9", name: "Pull", entryDate: try day("2026-12-16"),
                                       startedAt: "2026-12-16T17:00:00Z", endedAt: "2026-12-16T18:00:00Z", completedAt: "2026-12-16T18:00:00Z",
                                       draftState: .object(["manualDurationSec": .number(3600)]),
                                       notes: "ok", sourceRoutineId: "r", sourceRoutineDayId: "d",
                                       energy: WorkoutEnergy(activeCalories: 300),
                                       exercises: [.init(exerciseId: "e", orderIndex: 0, restSecDefault: 60, supersetGroup: "A", notes: "n", sets: [])],
                                       clientMutationId: "m")
        XCTAssertEqual(String(decoding: try JSONCoding.encoder.encode(input), as: UTF8.self),
                       #"{"clientMutationId":"m","completedAt":"2026-12-16T18:00:00Z","draftState":{"manualDurationSec":3600},"endedAt":"2026-12-16T18:00:00Z","energy":{"activeCalories":300},"entryDate":"2026-12-16","exercises":[{"exerciseId":"e","notes":"n","orderIndex":0,"restSecDefault":60,"sets":[],"supersetGroup":"A"}],"localSessionId":"l","name":"Pull","notes":"ok","sessionId":"s9","sourceRoutineDayId":"d","sourceRoutineId":"r","startedAt":"2026-12-16T17:00:00Z"}"#)
    }

    func testImportSendsFileAsIs() {
        let file = Data(#"{"sessions":[]}"#.utf8)
        let request = Endpoints.importWorkouts(json: file, idempotencyKey: "k")
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/workouts/import")
        XCTAssertEqual(request.body, file)
        XCTAssertEqual(request.idempotencyKey, "k")
        XCTAssertNotNil(Endpoints.importWorkouts(json: file).idempotencyKey)
    }

    func testCreatedIdPointers() {
        func id(_ pointer: String, _ json: String) -> String? { OfflineQueue.extract(pointer, from: Data(json.utf8))?.value }
        XCTAssertEqual(id(WorkoutResponsePointers.session, #"{"session":{"id":"s1"}}"#), "s1")
        XCTAssertEqual(id(WorkoutResponsePointers.committedSession, #"{"session":{"id":"s2"}}"#), "s2")
        XCTAssertEqual(id(WorkoutResponsePointers.sessionExercise, #"{"exercise":{"id":"x1"}}"#), "x1")
        XCTAssertEqual(id(WorkoutResponsePointers.set, #"{"set":{"id":12}}"#), "12")
        XCTAssertEqual(id(WorkoutResponsePointers.customExercise, #"{"exercise":{"id":"e1"}}"#), "e1")
        XCTAssertNil(id(WorkoutResponsePointers.session, #"{"session":{}}"#))
    }
}
