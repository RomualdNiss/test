import XCTest
@testable import FadioFeatures

/// Le nouveau parcours de séance : cardio, objectif, repos, notes, fin complète et correction.
@MainActor
final class WorkoutFlowTests: XCTestCase {
    private let bench = Exercise(id: "bench", key: "bench_press", name: "Développé couché", category: "strength", primaryMuscle: "chest")
    private let run = Exercise(id: "run", key: "treadmill", name: "Tapis de course", category: "cardio")

    private struct Setup {
        var engine: LiveWorkoutModel
        var writer: RecordingWriter
        var clock: TestClock
        var context: FadioContext
        var store: MemoryLiveWorkoutStore
    }

    private func setup(api: FakeAPI = FakeAPI()) async -> Setup {
        let clock = TestClock(), writer = RecordingWriter(), store = MemoryLiveWorkoutStore()
        let paris = TimeZone(identifier: "Europe/Paris")!
        let context = FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache(), now: { clock.now }), writer: writer,
                                   now: { clock.now }, timeZone: { paris })
        let engine = LiveWorkoutModel(context: context, store: store, deviceId: "iphone-test")
        await engine.start(.empty(name: nil))
        return Setup(engine: engine, writer: writer, clock: clock, context: context, store: store)
    }

    private func json(_ request: APIRequest?) -> [String: Any] {
        guard let body = request?.body else { return [:] }
        return (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }

    // MARK: Cardio

    func testCardioGetsOneLapAndTheTimerFillsIt() async throws {
        let t = await setup()
        await t.engine.addExercise(run)
        let exercise = try XCTUnwrap(t.engine.state?.exercises.first)
        XCTAssertEqual(exercise.kind, .cardio)
        XCTAssertEqual(exercise.sets.count, 1)
        let lap = exercise.sets[0].id

        t.engine.setCardioGoal(720, exerciseID: exercise.id, setID: lap)
        await t.engine.startCardio(exerciseID: exercise.id, setID: lap)
        t.clock.advance(300)
        await t.engine.toggleCardioPause()
        t.clock.advance(1_000)
        XCTAssertEqual(t.engine.state?.cardio?.elapsed(at: t.clock.now), 300, "la pause ne compte pas")
        XCTAssertNil(t.engine.state?.cardio?.goalDate, "en pause, l'objectif n'a pas d'heure")
        await t.engine.toggleCardioPause()
        t.clock.advance(554)
        let timer = try XCTUnwrap(t.engine.state?.cardio)
        XCTAssertTrue(timer.goalReached(at: t.clock.now))
        XCTAssertEqual(timer.elapsed(at: t.clock.now), 854, "le temps continue après l'objectif")
        XCTAssertEqual(timer.fraction(at: t.clock.now), 1)

        // L'app est fermée puis rouverte : le chrono n'a rien perdu.
        let reopened = LiveWorkoutModel(context: t.context, store: t.store, deviceId: "iphone-test")
        XCTAssertTrue(reopened.restore())
        XCTAssertEqual(reopened.state?.cardio?.elapsed(at: t.clock.now), 854)

        t.engine.stopCardio()
        XCTAssertNil(t.engine.state?.cardio)
        XCTAssertEqual(t.engine.state?.exercises[0].sets[0].durationSec, 854)

        // « Continuer le chrono » repart de là.
        await t.engine.startCardio(exerciseID: exercise.id, setID: lap)
        t.clock.advance(46)
        XCTAssertEqual(t.engine.state?.cardio?.elapsed(at: t.clock.now), 900)
        t.engine.stopCardio()
        await t.engine.edit(exerciseID: exercise.id, setID: lap) { $0.distanceKm = 2.5; $0.inclinePct = 1; $0.avgHr = 150 }
        await t.engine.complete(exerciseID: exercise.id, setID: lap)

        let body = json(t.writer.writes.last?.request)
        XCTAssertEqual(body["durationSec"] as? Double, 900)
        XCTAssertEqual(body["distanceKm"] as? Double, 2.5)
        XCTAssertEqual(body["avgInclinePct"] as? Double, 1)
        XCTAssertEqual(body["avgHr"] as? Double, 150)
        XCTAssertNil(body["goalSec"], "l'objectif reste sur l'iPhone")
        XCTAssertNil(t.engine.state?.rest, "pas de repos après une course")
        XCTAssertEqual(t.engine.state?.exercises[0].sets[0].paceSecPerKm, 360)
        XCTAssertEqual(try XCTUnwrap(t.engine.state?.exercises[0].sets[0].speedKmh), 10, accuracy: 0.001)

        t.engine.addSet(to: exercise.id)
        XCTAssertNil(t.engine.state?.exercises[0].sets[1].durationSec, "un nouveau tour part vide")
    }

    func testPausingTheSessionStopsTheCardioAndResumesIt() async throws {
        let t = await setup()
        await t.engine.addExercise(run)
        let exercise = try XCTUnwrap(t.engine.state?.exercises.first)
        await t.engine.startCardio(exerciseID: exercise.id, setID: exercise.sets[0].id)
        t.clock.advance(60)
        await t.engine.togglePause()
        t.clock.advance(100)
        await t.engine.togglePause()
        t.clock.advance(60)
        XCTAssertEqual(t.engine.state?.cardio?.elapsed(at: t.clock.now), 120)
        XCTAssertEqual(t.engine.state?.elapsed(at: t.clock.now), 120)

        // Le tour était déjà en pause : reprendre la séance ne le relance pas.
        await t.engine.toggleCardioPause()
        t.clock.advance(10)
        await t.engine.togglePause()
        t.clock.advance(10)
        await t.engine.togglePause()
        XCTAssertEqual(t.engine.state?.cardio?.isPaused, true)
        await t.engine.removeExercise(exercise.id)
        XCTAssertNil(t.engine.state?.cardio, "plus de tour, plus de chrono")
    }

    func testValidatingWhileTheTimerRunsKeepsItsTime() async throws {
        let t = await setup()
        await t.engine.addExercise(run)
        let exercise = try XCTUnwrap(t.engine.state?.exercises.first)
        await t.engine.startCardio(exerciseID: exercise.id, setID: exercise.sets[0].id)
        t.clock.advance(600)
        await t.engine.completeCurrentSet()
        XCTAssertNil(t.engine.state?.cardio)
        XCTAssertEqual(json(t.writer.writes.last?.request)["durationSec"] as? Double, 600)
    }

    func testPlankKeepsSetsAndRest() async {
        XCTAssertEqual(LiveExerciseKind(info: LiveExerciseInfo(category: "strength", defaultUnit: "duration")), .hold)
        XCTAssertEqual(LiveExerciseKind(info: LiveExerciseInfo(category: "sport")), .cardio)
        XCTAssertEqual(LiveExerciseKind(info: LiveExerciseInfo(category: "strength", defaultUnit: "kg")), .strength)
        XCTAssertEqual(LiveExerciseKind(info: nil), .strength)
    }

    func testWarmUpIsTimedUnlessChosenOtherwise() async {
        var info = LiveExerciseInfo(category: "mobility", defaultUnit: "mixed")
        XCTAssertEqual(LiveExerciseKind(info: info), .hold)
        info.unitChoice = "reps"
        XCTAssertEqual(LiveExerciseKind(info: info), .strength)
        info.unitChoice = "distance"
        XCTAssertEqual(LiveExerciseKind(info: info), .cardio)
        info.unitChoice = "mixed"
        XCTAssertEqual(LiveExerciseKind(info: info), .hold, "« mixte » laisse la main au catalogue")
        XCTAssertEqual(LiveExerciseKind(info: LiveExerciseInfo(category: "strength", defaultUnit: "mixed")), .strength)
    }

    func testChangingTheKindDuringTheSession() async throws {
        let t = await setup()
        let warmUp = Exercise(id: "warm", key: "warm_up", name: "Échauffement", category: "mobility", defaultUnit: "mixed")
        await t.engine.addExercise(warmUp)
        let id = try XCTUnwrap(t.engine.state?.exercises.first?.id)
        t.engine.applyPrevious(LivePrevious(sets: [LivePreviousSet(durationSec: 123)]), to: id)
        XCTAssertEqual(t.engine.state?.exercises[0].sets.first?.durationSec, 123, "la durée de la dernière fois est reprise")

        t.engine.setKind(.cardio, exerciseId: "warm")
        XCTAssertEqual(t.engine.state?.exercises[0].kind, .cardio)
        XCTAssertEqual(t.engine.state?.exercises[0].sets.count, 1)
        let lap = try XCTUnwrap(t.engine.state?.exercises[0].sets.first?.id)
        await t.engine.startCardio(exerciseID: id, setID: lap)

        t.engine.setKind(.strength, exerciseId: "warm")
        XCTAssertNil(t.engine.state?.cardio, "plus de cardio, plus de chrono")
        XCTAssertEqual(t.engine.state?.exercises[0].kind, .strength)
        XCTAssertEqual(t.engine.state?.exercises[0].sets.count, 3)
        XCTAssertNil(t.engine.state?.exercises[0].sets[0].durationSec)

        // Le choix survit à la fermeture de l'app.
        let reopened = LiveWorkoutModel(context: t.context, store: t.store, deviceId: "x")
        XCTAssertTrue(reopened.restore())
        XCTAssertEqual(reopened.state?.exercises[0].kind, .strength)
    }

    func testChosenKindIsSharedWithTheServer() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/exercise-preferences", .success(#"{"units":{"run":"reps"},"labels":{}}"#))
        let t = await setup(api: api)
        let catalog = ExerciseCatalogModel(context: t.context, persistence: MemoryExerciseCatalogPersistence())
        await catalog.loadUnitChoices()
        XCTAssertEqual(catalog.unitChoices["run"], "reps")
        await catalog.setUnitChoice(.distance, exerciseId: "run")
        XCTAssertEqual(t.writer.writes.last?.request.path, "/workouts/exercise-units/run")
        XCTAssertEqual(json(t.writer.writes.last?.request)["unit"] as? String, "distance")
        await catalog.loadUnitChoices()
        XCTAssertEqual(catalog.unitChoices["run"], "distance", "une ancienne réponse n'efface pas le choix")
    }

    func testCatalogFillsInAnOldSession() async throws {
        let t = await setup()
        await t.engine.addExercise(Exercise(id: "run", name: "Tapis"))
        XCTAssertEqual(t.engine.state?.exercises[0].kind, .strength)
        XCTAssertEqual(t.engine.state?.exercises[0].sets.count, 3)
        // Une séance gardée sans fiche : on enlève celle que l'ajout a mise.
        var old = try XCTUnwrap(t.engine.state)
        old.exercises[0].info = nil
        t.store.save(old)
        let engine = LiveWorkoutModel(context: t.context, store: t.store, deviceId: "x")
        let run = self.run
        engine.catalogLookup = { $0 == "run" ? run : nil }
        XCTAssertTrue(engine.restore())
        XCTAssertEqual(engine.state?.exercises[0].kind, .cardio)
        XCTAssertEqual(engine.state?.exercises[0].sets.count, 1)
    }

    // MARK: Repos

    func testRestRingEmptiesOverItsOwnLength() async throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var rest = RestTimer(startedAt: start, endsAt: start.addingTimeInterval(120), totalSec: 120)
        XCTAssertEqual(rest.fraction(at: start.addingTimeInterval(60)), 0.5)
        rest = rest.adjusted(by: -15, now: start.addingTimeInterval(60))
        XCTAssertEqual(rest.total, 120, "raccourcir ne remplit pas l'anneau")
        XCTAssertEqual(rest.fraction(at: start.addingTimeInterval(60)), 45.0 / 120)
        rest = rest.adjusted(by: 90, now: start.addingTimeInterval(60))
        XCTAssertEqual(rest.total, 135, "il ne grandit que si le temps restant le dépasse")
        XCTAssertEqual(rest.fraction(at: start.addingTimeInterval(60)), 1)

        let old = try JSONDecoder().decode(RestTimer.self, from: Data(#"{"startedAt":0,"endsAt":90}"#.utf8))
        XCTAssertEqual(old.total, 90, "un repos gardé par une ancienne version se relit")
    }

    func testRestartRest() async throws {
        let t = await setup()
        await t.engine.addExercise(bench)
        t.engine.adjustCurrentReps(by: 8)
        await t.engine.completeCurrentSet()
        t.clock.advance(50)
        t.engine.restartRest()
        XCTAssertEqual(t.engine.state?.rest?.remaining(at: t.clock.now), t.engine.state?.rest?.total)
    }

    // MARK: Corrections et notes

    func testClearedFieldsAreSentAsNull() async throws {
        let t = await setup()
        await t.engine.addExercise(run)
        let exercise = try XCTUnwrap(t.engine.state?.exercises.first)
        let lap = exercise.sets[0].id
        await t.engine.edit(exerciseID: exercise.id, setID: lap) { $0.durationSec = 600; $0.inclinePct = 4 }
        let before = t.writer.writes.count
        await t.engine.complete(exerciseID: exercise.id, setID: lap)
        XCTAssertEqual(t.writer.writes.count, before + 1, "un tour pas encore validé n'écrit rien")
        let saved = try XCTUnwrap(t.engine.state?.exercises[0].sets[0].id)
        await t.engine.edit(exerciseID: exercise.id, setID: saved) { $0.inclinePct = nil }
        let request = try XCTUnwrap(t.writer.writes.last?.request)
        XCTAssertEqual(request.method, .patch)
        XCTAssertTrue(json(request)["avgInclinePct"] is NSNull)
        XCTAssertEqual(json(request)["durationSec"] as? Double, 600)
    }

    func testNamesAndNotesAreSentOnlyWhenTheyChange() async throws {
        let t = await setup()
        let before = t.writer.writes.count
        await t.engine.saveInfo(name: "  ", notes: "")
        XCTAssertEqual(t.writer.writes.count, before)
        await t.engine.saveInfo(name: " Haut du corps ", notes: "En forme")
        XCTAssertEqual(json(t.writer.writes.last?.request)["name"] as? String, "Haut du corps")
        XCTAssertEqual(json(t.writer.writes.last?.request)["notes"] as? String, "En forme")
        await t.engine.saveInfo(name: "Haut du corps", notes: "")
        XCTAssertTrue(json(t.writer.writes.last?.request)["notes"] is NSNull)
        await t.engine.addExercise(bench)
        let id = try XCTUnwrap(t.engine.state?.exercises[0].id)
        await t.engine.saveNotes("Siège au cran 4", for: id)
        XCTAssertEqual(json(t.writer.writes.last?.request)["notes"] as? String, "Siège au cran 4")
        XCTAssertEqual(t.engine.state?.exercises[0].notes, "Siège au cran 4")
    }

    func testWarmupGoesFirstAndOnlyOnce() async throws {
        let t = await setup()
        await t.engine.addExercise(bench)
        let id = try XCTUnwrap(t.engine.state?.exercises[0].id)
        t.engine.addWarmup(WarmupPlan.steps(forWorkingWeight: 60), to: id)
        t.engine.addWarmup(WarmupPlan.steps(forWorkingWeight: 60), to: id)
        XCTAssertEqual(t.engine.state?.exercises[0].sets.map(\.setType), [.warmup, .warmup, .warmup, .normal, .normal, .normal])
    }

    // MARK: Fin

    private func finished(api: FakeAPI, cardio: Bool) async throws -> (Setup, FinishWorkoutModel) {
        let t = await setup(api: api)
        await t.engine.addExercise(bench)
        t.engine.adjustCurrentWeight(by: 60)
        t.engine.adjustCurrentReps(by: 8)
        await t.engine.completeCurrentSet()
        t.clock.advance(120)
        await t.engine.completeCurrentSet()
        if cardio {
            await t.engine.addExercise(run)
            let lap = try XCTUnwrap(t.engine.state?.exercises.last)
            await t.engine.edit(exerciseID: lap.id, setID: lap.sets[0].id) { $0.durationSec = 1_200; $0.distanceKm = 3.2 }
            await t.engine.complete(exerciseID: lap.id, setID: lap.sets[0].id)
        }
        t.clock.advance(1_680)
        let model = FinishWorkoutModel(context: t.context, live: try XCTUnwrap(t.engine.state))
        await model.load()
        return (t, model)
    }

    private func profileAPI(weight: String = "78") -> FakeAPI {
        let api = FakeAPI()
        api.on(.get, "/users/me", .success(#"{"id":"u1","currentWeightKg":\#(weight)}"#))
        api.on(.get, "/workouts/prs", .success(#"{"prs":[{"exerciseId":"bench","prType":"max_weight_kg","value":57.5},{"exerciseId":"other","prType":"max_weight_kg","value":10}]}"#))
        return api
    }

    func testFinishSendsEverythingInTheRightOrder() async throws {
        let (t, model) = try await finished(api: profileAPI(), cardio: true)
        XCTAssertEqual(model.durationSec, 1_800)
        XCTAssertEqual(model.endsAt, t.clock.now)
        XCTAssertEqual(model.mode, .automatic)
        XCTAssertTrue(model.hasCardio)
        XCTAssertEqual(model.suggestion, .muscles([.chest]))
        XCTAssertEqual(model.skippedSets, 1)
        XCTAssertEqual(model.newRecords.map(\.exerciseId), ["bench"])
        XCTAssertEqual(model.newRecords.first?.previous, 57.5)
        XCTAssertTrue(model.shares, "partagée par défaut, comme la webapp")
        XCTAssertTrue(model.canSave)
        model.name = "Haut du corps"
        model.notes = "Bien"
        model.steps = 3_100
        model.shareNote = " Record ! "
        model.setDuration(2_100)
        XCTAssertEqual(model.endsAt, t.clock.now, "allonger la durée recule le début")

        let before = t.writer.writes.count
        let id = await model.finish(with: t.engine, fallbackName: "Séance")
        let sent = t.writer.writes.dropFirst(before).map(\.request)
        let base = "/workouts/sessions/\(try XCTUnwrap(id))"
        XCTAssertEqual(sent.map(\.path), [base, base + "/finish", base, "/social/workouts/\(id!)/share"])
        XCTAssertEqual(json(sent[0])["name"] as? String, "Haut du corps")
        let energy = try XCTUnwrap(json(sent[1])["energy"] as? [String: Any])
        XCTAssertEqual(energy["source"] as? String, "automatic")
        XCTAssertEqual(energy["sessionSteps"] as? Double, 3_100)
        XCTAssertEqual((energy["details"] as? [String: Any])?["methodVersion"] as? String, WorkoutCalories.methodVersion)
        XCTAssertGreaterThan(energy["activeCalories"] as? Double ?? 0, 100)
        let times = json(sent[2])
        XCTAssertEqual(WorkoutDates.parse(times["endedAt"] as? String), t.clock.now)
        XCTAssertEqual(WorkoutDates.parse(times["startedAt"] as? String), t.clock.now.addingTimeInterval(-2_100))
        XCTAssertEqual((times["draftState"] as? [String: Any])?["manualDurationSec"] as? Double, 2_100)
        XCTAssertEqual(json(sent[3])["note"] as? String, "Record !")

        let local = try XCTUnwrap(t.engine.lastFinished)
        XCTAssertEqual(local.exercises.map(\.sets.count), [2, 1], "les séries jamais validées ne restent pas")
        XCTAssertEqual(local.elapsed(at: t.clock.now), 2_100)
        let summary = WorkoutSummaryModel(context: t.context, sessionId: id!, local: local, completion: t.engine.lastCompletion)
        XCTAssertEqual(summary.duration(now: t.clock.now), 2_100)
        XCTAssertEqual(summary.name, "Haut du corps")
        XCTAssertEqual(summary.calories, energy["activeCalories"] as? Double)
        XCTAssertEqual(summary.muscles.map(\.group), [.chest])
        XCTAssertEqual(summary.totals?.cardio?.distanceKm, 3.2)
    }

    func testStrengthOnlyNeverSendsStepsAndSharingCanBeOff() async throws {
        let (t, model) = try await finished(api: profileAPI(), cardio: false)
        XCTAssertFalse(model.hasCardio)
        model.steps = 5_000
        model.shares = false
        let before = t.writer.writes.count
        _ = await model.finish(with: t.engine, fallbackName: "Séance")
        let sent = t.writer.writes.dropFirst(before).map(\.request)
        XCTAssertFalse(sent.contains { $0.path.hasPrefix("/social") })
        XCTAssertEqual(json(sent.first)["name"] as? String, "Séance", "un champ vide prend le nom proposé")
        let energy = try XCTUnwrap(sent.compactMap { self.json($0)["energy"] as? [String: Any] }.first)
        XCTAssertNil(energy["sessionSteps"])
    }

    func testExercisesWithoutAnyDoneSetAreRemoved() async throws {
        let (t, model) = try await finished(api: profileAPI(), cardio: false)
        await t.engine.addExercise(run)
        let unused = try XCTUnwrap(t.engine.state?.exercises.last?.id)
        _ = await model.finish(with: t.engine, fallbackName: "Séance")
        XCTAssertTrue(t.writer.writes.contains { $0.request.method == .delete && $0.request.path.hasSuffix("/exercises/\(unused)") })
        XCTAssertEqual(t.engine.lastFinished?.exercises.count, 1)
    }

    func testWithoutAWeightTheManualModeIsProposed() async throws {
        let (_, model) = try await finished(api: FakeAPI(), cardio: false)
        XCTAssertEqual(model.mode, .manual)
        XCTAssertEqual(model.problem, .missingCalories)
        XCTAssertFalse(model.canSave)
        model.manualCalories = 240
        XCTAssertTrue(model.canSave)
        let energy = model.completion(fallbackName: "x").energy
        XCTAssertEqual(energy?.activeCalories, 240)
        XCTAssertEqual(energy?.sourceValue, .manual)
        model.chooseMode(.automatic)
        XCTAssertEqual(model.problem, .noEstimate(.missingWeight))
    }

    func testManualStartsFromTheEstimateAndTimesAreChecked() async throws {
        let (t, model) = try await finished(api: profileAPI(), cardio: true)
        let automatic = model.calories
        model.chooseMode(.manual)
        XCTAssertEqual(model.manualCalories, automatic)
        model.setDuration(600)
        XCTAssertEqual(model.problem, .shorterThanLaps(1_200))
        model.setDuration(1_800)
        model.setStart(t.clock.now)
        XCTAssertEqual(model.problem, .endsInFuture)
        model.setStart(t.clock.now.addingTimeInterval(-90_000))
        XCTAssertNil(model.problem)
        XCTAssertEqual(model.completion(fallbackName: "x").day, DayKey("2026-12-15"), "le jour suit le début")
    }

    // MARK: Correction d'une séance passée

    func testEditingAPastSessionSendsOnlyWhatChanged() async throws {
        let t = await setup(api: profileAPI())
        let raw = #"{"id":"s1","name":"Push","notes":"Ok","status":"completed","entryDate":"2026-12-14","startedAt":"2026-12-14T17:00:00.000Z","finishedAt":"2026-12-14T18:00:00.000Z","draftState":{"color":"violet"},"energy":{"activeCalories":210,"source":"manual"},"exercises":[{"id":"e1","exerciseId":"bench","exercise":{"id":"bench","name":"Développé couché","category":"strength","primaryMuscles":["chest"]},"sets":[{"id":"x1","setIndex":1,"reps":8,"weightKg":60,"completed":true}]}]}"#
        let session = try JSONCoding.decoder.decode(WorkoutSession.self, from: Data(raw.utf8))
        let model = FinishWorkoutModel(context: t.context, session: session)
        await model.load()
        XCTAssertEqual(model.durationSec, 3_600)
        XCTAssertEqual(model.mode, .manual)
        XCTAssertEqual(model.manualCalories, 210)
        XCTAssertFalse(model.shares)
        let before = t.writer.writes.count
        try await model.saveEdits(fallbackName: "Séance")
        XCTAssertEqual(t.writer.writes.count, before, "rien de changé, rien d'envoyé")

        model.notes = ""
        model.setDuration(3_000)
        model.chooseMode(.automatic)
        try await model.saveEdits(fallbackName: "Séance")
        let sent = t.writer.writes.dropFirst(before).map(\.request)
        XCTAssertEqual(sent.map(\.path), ["/workouts/sessions/s1", "/workouts/sessions/s1/energy"])
        let patch = json(sent.first)
        XCTAssertNil(patch["name"])
        XCTAssertTrue(patch["notes"] is NSNull)
        XCTAssertEqual(WorkoutDates.parse(patch["startedAt"] as? String), WorkoutDates.parse("2026-12-14T17:00:00Z"), "le début ne bouge pas")
        let draft = try XCTUnwrap(patch["draftState"] as? [String: Any])
        XCTAssertEqual(draft["color"] as? String, "violet", "le brouillon du serveur est gardé")
        XCTAssertEqual(draft["manualDurationSec"] as? Double, 3_000)
        XCTAssertEqual(json(sent.last)["source"] as? String, "automatic")
    }

    func testSuggestedNameIsTheActivityForCardioOnly() async throws {
        let t = await setup()
        await t.engine.addExercise(run)
        let lap = try XCTUnwrap(t.engine.state?.exercises.first)
        await t.engine.edit(exerciseID: lap.id, setID: lap.sets[0].id) { $0.durationSec = 600 }
        await t.engine.completeCurrentSet()
        XCTAssertEqual(WorkoutNameSuggestion.make(try XCTUnwrap(t.engine.state)), .activity("Tapis de course"))
    }

    func testOldSavedSessionStillDecodes() async throws {
        let old = #"{"exercises":[{"exerciseId":"b","id":"e","name":"Couché","sets":[{"completed":false,"id":"s","isPersisted":false,"setType":"normal"}]}],"pausedTotal":0,"sessionId":"x","startedAt":0,"day":"2026-12-20","needsRoutineReconcile":false}"#
        let state = try JSONDecoder().decode(LiveWorkoutState.self, from: Data(old.utf8))
        XCTAssertNil(state.cardio)
        XCTAssertNil(state.exercises[0].info)
        XCTAssertEqual(state.exercises[0].kind, .strength)
    }
}
