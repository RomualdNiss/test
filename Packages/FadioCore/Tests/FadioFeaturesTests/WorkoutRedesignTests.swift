import XCTest
@testable import FadioFeatures

// Refonte, lot 3 « Entraînement » : calculs en séance, charge, séance express, fiche exercice,
// formes du serveur FitTrack et démo.

private let paris = TimeZone(identifier: "Europe/Paris")!
/// Jeudi 17 décembre 2026, 11 h à Paris.
private let thursday = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!

private func day(_ raw: String) -> DayKey { DayKey(raw)! }

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

private func exercise(_ json: String) throws -> Exercise { try decode(Exercise.self, json) }

final class WorkoutRedesignTests: XCTestCase {

    // MARK: Disques

    func testPlatesPerSideForExactLoad() {
        let loading = PlateCalculator(barKg: 20).loading(for: 100)
        XCTAssertEqual(loading.perSide, [25, 15])
        XCTAssertTrue(loading.isExact)
        XCTAssertEqual(loading.totalKg, 100)
    }

    func testPlatesUseSmallChangeAndReportRemainder() {
        let loading = PlateCalculator(barKg: 20).loading(for: 62.5)
        XCTAssertEqual(loading.perSide, [20, 1.25])
        XCTAssertTrue(loading.isExact)

        let odd = PlateCalculator(barKg: 20, plates: [20, 10, 5]).loading(for: 67.5)
        XCTAssertEqual(odd.perSide, [20])
        XCTAssertEqual(odd.missingPerSideKg, 3.75, accuracy: 0.001)
        XCTAssertEqual(odd.totalKg, 60)
        XCTAssertFalse(odd.isExact)
    }

    func testPlatesBelowBarAndCustomList() {
        XCTAssertEqual(PlateCalculator(barKg: 20).loading(for: 15).perSide, [])
        XCTAssertEqual(PlateCalculator.decode("10, 25,abc,5"), [25, 10, 5])
        XCTAssertEqual(PlateCalculator.decode(""), PlateCalculator.standardPlates)
        XCTAssertEqual(PlateCalculator.decode(PlateCalculator.encode([2.5, 20])), [20, 2.5])
    }

    // MARK: 1RM, échauffement, suggestion, RPE

    func testEpleyMatchesServerFormula() {
        XCTAssertEqual(OneRepMax.epley(weightKg: 100, reps: 1), 100)
        XCTAssertEqual(OneRepMax.epley(weightKg: 100, reps: 10), 133.3)
        XCTAssertEqual(OneRepMax.epley(weightKg: 60, reps: 0), 0)
    }

    func testWarmupLadderRoundsToIncrementAndStaysBelowWorkingWeight() {
        let steps = WarmupPlan.steps(forWorkingWeight: 100)
        XCTAssertEqual(steps.map(\.weightKg), [40, 60, 80])
        XCTAssertEqual(steps.map(\.reps), [10, 6, 3])

        let light = WarmupPlan.steps(forWorkingWeight: 20, increment: 2.5, minimumKg: 20)
        XCTAssertTrue(light.isEmpty, "barre vide = charge de travail : pas d'échauffement chargé")

        let dumbbells = WarmupPlan.steps(forWorkingWeight: 24, increment: 2)
        XCTAssertEqual(dumbbells.map(\.weightKg), [10, 14, 20])
    }

    func testDoubleProgressionSuggestion() {
        let range = SetTarget(sets: 3, repRangeMin: 8, repRangeMax: 12)
        let heavier = LoadSuggestion.next(lastWeightKg: 60, lastReps: 12, target: range)
        XCTAssertEqual(heavier, LoadSuggestion(weightKg: 62.5, reps: 8, reason: .topOfRange))

        let moreReps = LoadSuggestion.next(lastWeightKg: 60, lastReps: 9, target: range)
        XCTAssertEqual(moreReps, LoadSuggestion(weightKg: 60, reps: 10, reason: .addRep))

        XCTAssertEqual(LoadSuggestion.next(lastWeightKg: 60, lastReps: 9, target: nil)?.reason, .repeatLast)
        XCTAssertNil(LoadSuggestion.next(lastWeightKg: nil, lastReps: 9, target: range))
    }

    func testRPEScale() {
        XCTAssertEqual(RPEScale.values, [6, 7, 8, 9, 10])
        XCTAssertEqual(RPEScale.repsInReserve(10), 0)
        XCTAssertEqual(RPEScale.repsInReserve(8), 2)
        XCTAssertEqual(RPEScale.repsInReserve(3), 4)
    }

    // MARK: Charge et semaine

    private let loadJSON = #"""
    {"from":"2026-11-16","to":"2026-12-17","sessions":[
      {"sessionId":"a","entryDate":"2026-12-16","name":"Push","isCardio":false,"durationSec":3600,"volumeKg":4000,"sets":10,"reps":80,
       "byMuscle":[{"group":"chest","sets":6,"volumeKg":3000},{"group":"arms","sets":4,"volumeKg":1000}]},
      {"sessionId":"b","entryDate":"2026-12-12","name":"Jambes","volumeKg":2000,"sets":8,"byMuscle":[{"group":"legs","sets":8,"volumeKg":2000}]},
      {"sessionId":"c","entryDate":"2026-11-25","name":"Push","volumeKg":2000,"sets":10,"byMuscle":[{"group":"chest","sets":10,"volumeKg":2000}]},
      {"sessionId":"d","entryDate":"2026-12-01","name":"Course","isCardio":true,"durationSec":1800,"distanceKm":5,"byMuscle":[{"group":"cardio","sets":1}]}
    ]}
    """#

    func testLoadSummaryDecodesServerSessions() throws {
        let summary = try decode(LoadSummary.self, loadJSON)
        XCTAssertEqual(summary.sessions.count, 4)
        XCTAssertEqual(summary.sessions.first?.day, day("2026-12-16"))
        XCTAssertEqual(summary.sessions.first?.byMuscle.map(\.muscle), ["chest", "arms"])
        XCTAssertEqual(summary.sessions.first?.volumeKg, 4000)
        XCTAssertTrue(summary.groups.isEmpty, "le serveur FitTrack ne rend que les séances")
    }

    func testTrainingLoadAcuteChronicAndMuscles() throws {
        let summary = try decode(LoadSummary.self, loadJSON)
        let load = TrainingLoad(summary: summary, today: day("2026-12-17"))
        XCTAssertEqual(load.acute, 6000)
        XCTAssertEqual(load.chronic, 2000, "8 000 kg sur 28 jours / 4")
        XCTAssertEqual(load.ratio, 3)
        XCTAssertEqual(load.zone, .high)
        XCTAssertEqual(load.muscles.map(\.muscle), ["legs", "chest", "arms"])
        XCTAssertEqual(load.intensity(of: "chest"), 0.75)
        XCTAssertEqual(load.cardio.map(\.sessionId), ["d"])

        XCTAssertEqual(LoadZone(ratio: 0.5), .low)
        XCTAssertEqual(LoadZone(ratio: 1.0), .ideal)
        XCTAssertEqual(LoadZone(ratio: 1.31), .high)
    }

    func testWeeklyVolumeSeriesAndTrend() throws {
        let summary = try decode(LoadSummary.self, loadJSON)
        let series = WeeklyVolume.series(summary, currentWeekStart: day("2026-12-14"), count: 4)
        XCTAssertEqual(series.map(\.weekStart.rawValue), ["2026-11-23", "2026-11-30", "2026-12-07", "2026-12-14"])
        XCTAssertEqual(series.map(\.value), [2000, 0, 2000, 4000])
        XCTAssertEqual(WeeklyVolume.trendPercent(series), 100)
        XCTAssertNil(WeeklyVolume.trendPercent([]))
        // Semaine en cours encore vide : pas de « −100 % ».
        var emptyThisWeek = series
        emptyThisWeek[emptyThisWeek.count - 1].value = 0
        XCTAssertNil(WeeklyVolume.trendPercent(emptyThisWeek))
    }

    func testWeekDaysAndTodayTraining() throws {
        let page = try decode(WorkoutSessionPage.self, #"""
        {"sessions":[
          {"id":"s1","name":"Push","entryDate":"2026-12-14","status":"completed","sourceRoutineId":"r1","sourceRoutineDayId":"d1"},
          {"id":"s2","name":"Pull","entryDate":"2026-12-17","status":"planned"},
          {"id":"s3","name":"Annulée","entryDate":"2026-12-15","status":"cancelled"}
        ]}
        """#)
        let week = TrainingWeekDay.week(from: day("2026-12-14"), today: day("2026-12-17"), sessions: page.sessions)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week[0].state, .done)
        XCTAssertEqual(week[1].state, .rest)
        XCTAssertEqual(week[3].state, .planned)
        XCTAssertTrue(week[3].isToday)

        if case .planned(let session) = TodayTraining.pick(today: day("2026-12-17"), sessions: page.sessions, routines: [], recent: []) {
            XCTAssertEqual(session.id, "s2")
        } else {
            XCTFail("la séance prévue aujourd'hui passe en premier")
        }

        let routines = try decode(RoutineList.self, #"""
        {"routines":[{"id":"r1","name":"PPL","days":[
          {"id":"d1","name":"Push","dayIndex":0,"exercises":[{"id":"e1","exerciseId":"x1","orderIndex":0}]},
          {"id":"d2","name":"Pull","dayIndex":1,"exercises":[{"id":"e2","exerciseId":"x2","orderIndex":0}]}]}]}
        """#).routines
        let next = TodayTraining.pick(today: day("2026-12-16"), sessions: [], routines: routines, recent: page.sessions)
        if case .nextRoutineDay(_, let nextDay) = next {
            XCTAssertEqual(nextDay.id, "d2", "le jour qui suit le dernier fait")
        } else {
            XCTFail("sans séance prévue, on propose le jour suivant du programme")
        }
        XCTAssertEqual(TodayTraining.pick(today: day("2026-12-16"), sessions: [], routines: [], recent: []), .nothingPlanned)
        XCTAssertEqual(TodayTraining.lastDone(on: day("2026-12-14"), sessions: page.sessions)?.id, "s1")
        XCTAssertNil(TodayTraining.lastDone(on: day("2026-12-15"), sessions: page.sessions), "une séance annulée n'est pas faite")
    }

    func testRecordKind() {
        XCTAssertEqual(RecordKind("best_e1rm_kg"), .oneRepMax)
        XCTAssertEqual(RecordKind("max_weight_kg"), .weight)
        XCTAssertEqual(RecordKind("max_reps"), .reps)
        XCTAssertEqual(RecordKind("max_volume_kg"), .volume)
        XCTAssertEqual(RecordKind(nil), .other)
    }

    // MARK: Séance express et remplacement

    private func catalog() throws -> [Exercise] {
        try decode(ExerciseCatalogPage.self, #"""
        {"exercises":[
          {"id":"bench","name":"Développé couché","category":"strength","primaryMuscle":"chest","secondaryMuscles":["triceps","shoulders"],"equipment":"barbell"},
          {"id":"incline","name":"Développé incliné haltères","category":"strength","primaryMuscle":"chest","secondaryMuscles":["triceps","shoulders"],"equipment":"dumbbell"},
          {"id":"machine","name":"Presse pectoraux","category":"strength","primaryMuscle":"chest","secondaryMuscles":["triceps"],"equipment":"machine"},
          {"id":"squat","name":"Squat","category":"strength","primaryMuscle":"quads","equipment":"barbell"},
          {"id":"old","name":"Vieux","primaryMuscle":"chest","archived":true}
        ]}
        """#).exercises
    }

    func testAlternativesShareThePrimaryMuscle() throws {
        let list = try catalog()
        let bench = try XCTUnwrap(list.first { $0.id == "bench" })
        XCTAssertEqual(ExerciseAlternatives.list(for: bench, in: list).map(\.id), ["incline", "machine"])
        XCTAssertEqual(ExerciseAlternatives.list(for: bench, in: list, avoiding: ["dumbbell"]).map(\.id), ["machine"])
    }

    func testExpressPlanFitsTheTimeAndSwapsBarbellWhenCrowded() throws {
        let routine = try decode(RoutineEnvelope.self, #"""
        {"routine":{"id":"r1","days":[{"id":"d1","name":"Push","exercises":[
          {"id":"a","exerciseId":"bench","name":"Développé couché","orderIndex":0,"targetSets":4,"repRangeMin":6,"repRangeMax":8,"restSecDefault":150},
          {"id":"b","exerciseId":"ohp","name":"Développé militaire","orderIndex":1,"targetSets":3},
          {"id":"c","exerciseId":"dips","name":"Dips","orderIndex":2,"targetSets":3},
          {"id":"d","exerciseId":"fly","name":"Écarté","orderIndex":3,"targetSets":3},
          {"id":"e","exerciseId":"curl","name":"Curl","orderIndex":4,"targetSets":3}]}]}}
        """#).routine
        let dayPlan = try XCTUnwrap(routine?.days?.first)

        let short = ExpressWorkout.plan(from: dayPlan, duration: .short)
        XCTAssertEqual(short.map(\.exerciseId), ["bench", "ohp", "dips"])
        XCTAssertEqual(short.map(\.sets), [3, 3, 3])
        XCTAssertEqual(short[0].restSec, 75)
        XCTAssertNil(short[0].supersetGroup)
        XCTAssertEqual(short[1].supersetGroup, ExpressWorkout.supersetGroup)
        XCTAssertEqual(short[2].supersetGroup, ExpressWorkout.supersetGroup)
        XCTAssertLessThanOrEqual(ExpressWorkout.estimatedMinutes(short), 20)

        XCTAssertEqual(ExpressWorkout.plan(from: dayPlan, duration: .long).count, 4)
        XCTAssertTrue(ExpressWorkout.plan(from: dayPlan, duration: .long).allSatisfy { $0.supersetGroup == nil })

        let crowded = ExpressWorkout.plan(from: dayPlan, duration: .short, crowdedGym: true, catalog: try catalog())
        XCTAssertEqual(crowded.first?.exerciseId, "incline", "salle pleine : la barre laisse place aux haltères")
        XCTAssertEqual(crowded.first?.name, "Développé incliné haltères")
    }

    // MARK: Fiche exercice

    func testExerciseDecodesDatasetFields() throws {
        let item = try exercise(#"""
        {"id":"x","key":"gv-0025","name":"Développé couché","nameEn":"barbell bench press","primaryMuscle":"chest",
         "primaryMuscles":["chest"],"secondaryMuscles":["triceps"],"gifUrl":"videos/0025-EIeI8Vf.gif","target":"pectorals",
         "instructionsShort":"Descends la barre.","attribution":"ExerciseDB",
         "instructions":{"fr":"Allonge-toi.\nPousse.","en":"Lie down."},
         "instructionSteps":{"fr":["1. Allonge-toi","2. Pousse"],"en":"Lie down","de":[]}}
        """#)
        XCTAssertEqual(item.nameEn, "barbell bench press")
        XCTAssertEqual(item.gifUrl, "videos/0025-EIeI8Vf.gif")
        XCTAssertEqual(item.instructions?["fr"], "Allonge-toi.\nPousse.")
        XCTAssertEqual(item.instructionSteps?["fr"], ["1. Allonge-toi", "2. Pousse"])
        XCTAssertEqual(item.instructionSteps?["en"], ["Lie down"])
        XCTAssertNil(item.instructionSteps?["de"], "une liste vide n'est pas gardée")

        let empty = try exercise(#"{"id":"y","name":"Perso","gifUrl":""}"#)
        XCTAssertNil(empty.gifUrl)
        XCTAssertNil(empty.instructionSteps)
    }

    func testTechniquePicksLanguageWithFallback() throws {
        let item = try exercise(#"""
        {"id":"x","name":"Squat","primaryMuscle":"quads","secondaryMuscles":["glutes","quads"],
         "instructionSteps":{"en":["Stand","Squat"],"fr":["1. Debout","2) Descends"]}}
        """#)
        let french = ExerciseTechnique(exercise: item, languages: ["fr-FR"])
        XCTAssertEqual(french.steps, ["1. Debout", "2) Descends"])
        XCTAssertEqual(french.primaryMuscles, ["quads"])
        XCTAssertEqual(french.secondaryMuscles, ["glutes"])

        let german = ExerciseTechnique(exercise: item, languages: ["de"])
        XCTAssertEqual(german.steps, ["1. Debout", "2) Descends"], "de → fr avant en")

        let text = try exercise(#"{"id":"z","name":"Gainage","instructions":{"en":"1. Lie down\n2. Hold"}}"#)
        XCTAssertEqual(ExerciseTechnique(exercise: text, languages: ["fr"]).steps, ["Lie down", "Hold"])

        let short = try exercise(#"{"id":"w","name":"Curl","target":"biceps","instructionsShort":"Coudes fixes."}"#)
        let shortTechnique = ExerciseTechnique(exercise: short, languages: ["fr"])
        XCTAssertEqual(shortTechnique.text, "Coudes fixes.")
        XCTAssertEqual(shortTechnique.primaryMuscles, ["biceps"])
        XCTAssertTrue(ExerciseTechnique(exercise: try exercise(#"{"id":"v"}"#), languages: ["fr"]).isEmpty)
    }

    func testMediaIndexMatchesOnlyEmbeddedValidatedGIFs() throws {
        let index = ExerciseMediaIndex(data: Data(#"[{"id":"0025","name":"barbell bench press"},{"id":"0313","name":"dumbbell hammer curl","secondary_muscles":["forearms"]}]"#.utf8))
        XCTAssertEqual(index.entries.count, 2)
        XCTAssertEqual(index.entries[1].secondaryMuscles, ["forearms"])

        XCTAssertEqual(index.mediaID(for: try exercise(#"{"id":"a","key":"gv-0313"}"#)), "0313")
        XCTAssertEqual(index.mediaID(for: try exercise(#"{"id":"b","gifUrl":"https://cdn/videos/0025-abc.gif"}"#)), "0025")
        XCTAssertEqual(index.mediaID(for: try exercise(#"{"id":"c","name":"Curl marteau","nameEn":"Dumbbell Hammer-Curl"}"#)), "0313")
        XCTAssertNil(index.mediaID(for: try exercise(#"{"id":"d","key":"gv-9999","name":"Autre"}"#)))

        XCTAssertTrue(ExerciseMediaIndex(data: Data("[]".utf8)).entries.isEmpty, "aucun GIF validé : rien d'embarqué")
        XCTAssertNil(ExerciseMediaIndex(data: nil).mediaID(for: try exercise(#"{"id":"a","key":"gv-0313"}"#)))
    }

    func testProgressionDecodesServerShape() throws {
        let progression = try decode(ExerciseProgression.self, #"""
        {"exercise":{"id":"ex-bench","name":"Développé couché","instructionSteps":{"fr":["Allonge-toi"]}},
         "points":[{"sessionId":"s1","entryDate":"2026-12-10","sessionName":"Push","bestWeightKg":60,"bestReps":8,"bestE1rmKg":76,
                    "sets":[{"setIndex":0,"reps":8,"weightKg":60,"isWarmup":false},{"setIndex":1,"reps":10,"weightKg":40,"isWarmup":true}]}],
         "prs":[{"id":"p1","exerciseId":"ex-bench","prType":"max_weight_kg","value":60,"unit":"kg","achievedAt":"2026-12-10T18:00:00Z"}]}
        """#)
        XCTAssertEqual(progression.exercise?.instructionSteps?["fr"], ["Allonge-toi"])
        let point = try XCTUnwrap(progression.points.first)
        XCTAssertEqual(point.estimatedOneRepMaxKg, 76)
        XCTAssertEqual(point.sessionName, "Push")
        XCTAssertEqual(point.sets?.count, 2)
        XCTAssertEqual(point.sets?.last?.isWarmup, true)
        XCTAssertEqual(progression.records.first?.type, "max_weight_kg")
        XCTAssertEqual(progression.records.first?.unit, "kg")
    }

    // MARK: Séance en direct

    @MainActor
    private func makeEngine(writer: RecordingWriter) -> LiveWorkoutModel {
        let api = FakeAPI()
        let context = FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache(), now: { thursday }),
                                   writer: writer, now: { thursday }, timeZone: { paris })
        return LiveWorkoutModel(context: context, store: MemoryLiveWorkoutStore(), resolver: nil, deviceId: "iphone-test")
    }

    @MainActor
    func testPendingPlanBuildsTheEmptySessionOnce() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        engine.pendingPlan = [
            LivePlanItem(exerciseId: "bench", name: "Développé couché", sets: 3, repMin: 6, repMax: 8, restSec: 75),
            LivePlanItem(exerciseId: "fly", name: "Écarté", sets: 2, restSec: 75, supersetGroup: "ss"),
        ]
        await engine.start(.empty(name: "Express"))

        let state = try XCTUnwrap(engine.state)
        XCTAssertEqual(state.exercises.map(\.exerciseId), ["bench", "fly"])
        XCTAssertEqual(state.exercises[0].sets.count, 3)
        XCTAssertEqual(state.exercises[0].sets.first?.reps, 6)
        XCTAssertEqual(state.exercises[1].supersetGroup, "ss")
        XCTAssertNil(engine.pendingPlan, "le plan ne sert qu'une fois")
        let added = writer.writes.filter { $0.request.path == "/workouts/sessions/\(state.sessionId)/exercises" }
        XCTAssertEqual(added.count, 2)
    }

    @MainActor
    func testRPEIsSentWithTheSetAndSuggestionApplies() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        engine.pendingPlan = [LivePlanItem(exerciseId: "bench", name: "Développé couché", sets: 2, repMin: 8, repMax: 12)]
        await engine.start(.empty(name: "Libre"))
        let exerciseID = try XCTUnwrap(engine.state?.exercises.first?.id)

        engine.applyPrevious(LivePrevious(weightKg: 60, reps: 12), to: exerciseID)
        let live = try XCTUnwrap(engine.state?.exercises.first)
        let suggestion = try XCTUnwrap(engine.suggestion(for: live))
        XCTAssertEqual(suggestion.weightKg, 62.5)
        engine.applyLoad(weightKg: suggestion.weightKg, reps: suggestion.reps, to: exerciseID)
        XCTAssertEqual(engine.state?.exercises.first?.sets.map(\.weightKg), [62.5, 62.5])

        engine.setCurrentRPE(8)
        await engine.completeCurrentSet()
        let setWrite = try XCTUnwrap(writer.writes.last)
        let body = try XCTUnwrap(setWrite.request.body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(object["rpe"] as? Double, 8)
        XCTAssertEqual(object["weightKg"] as? Double, 62.5)
    }

    @MainActor
    func testReplaceKeepsDoneSetsOnTheOldExercise() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        engine.pendingPlan = [LivePlanItem(exerciseId: "bench", name: "Développé couché", sets: 3)]
        await engine.start(.empty(name: "Libre"))
        let oldID = try XCTUnwrap(engine.state?.exercises.first?.id)
        await engine.completeCurrentSet()

        let incline = try exercise(#"{"id":"incline","name":"Développé incliné haltères","primaryMuscle":"chest"}"#)
        await engine.replaceExercise(oldID, with: incline)

        let state = try XCTUnwrap(engine.state)
        XCTAssertEqual(state.exercises.map(\.exerciseId), ["bench", "incline"])
        XCTAssertEqual(state.exercises[0].sets.count, 1, "la série faite reste")
        XCTAssertEqual(state.exercises[1].sets.count, 2, "les séries restantes passent au remplaçant")
        XCTAssertEqual(state.currentExerciseID, state.exercises[1].id)
    }

    @MainActor
    func testReplaceBeforeAnySetSwapsInPlace() async throws {
        let writer = RecordingWriter()
        let engine = makeEngine(writer: writer)
        engine.pendingPlan = [LivePlanItem(exerciseId: "bench", name: "Développé couché", sets: 3)]
        await engine.start(.empty(name: "Libre"))
        let oldID = try XCTUnwrap(engine.state?.exercises.first?.id)

        await engine.replaceExercise(oldID, with: try exercise(#"{"id":"machine","name":"Presse pectoraux"}"#))
        let state = try XCTUnwrap(engine.state)
        XCTAssertEqual(state.exercises.map(\.exerciseId), ["machine"])
        XCTAssertEqual(state.exercises[0].sets.count, 3)
        XCTAssertTrue(writer.writes.contains { $0.request.method == .delete && $0.request.path.hasSuffix(oldID) })
    }

    // MARK: Séance à deux

    @MainActor
    func testDuoIsKeptOnThisIPhone() async {
        let memory = WorkoutLocalMemory(store: InMemoryWorkoutStore())
        XCTAssertFalse(memory.duo.hasPartner)
        memory.duo = DuoWorkout(partnerName: "Léa", routineId: "r1", dayId: "d1")
        memory.setPartnerLoad("40 × 8", for: "bench")
        memory.setPartnerLoad("  ", for: "fly")
        XCTAssertEqual(memory.duo.partnerName, "Léa")
        XCTAssertEqual(memory.duo.partnerLoads, ["bench": "40 × 8"])
        memory.resetDuo()
        XCTAssertFalse(memory.duo.hasPartner)
    }

    // MARK: Démo

    @MainActor
    func testDemoServesTheTrainingScreens() async throws {
        let context = DemoServer.context(now: thursday, timeZone: paris)
        let home = TrainingHomeModel(context: context)
        await home.load()
        XCTAssertNil(home.routines.error)
        XCTAssertNil(home.loadSummary.error)
        XCTAssertNil(home.records.error)
        XCTAssertFalse(home.latestRecords.isEmpty)
        XCTAssertEqual(home.weeklyVolume().count, TrainingHomeModel.volumeWeeks)
        XCTAssertTrue(home.weeklyVolume().contains { $0.value > 0 })
        let load = try XCTUnwrap(home.trainingLoad())
        XCTAssertGreaterThan(load.acute, 0)
        XCTAssertFalse(load.muscles.isEmpty)
        if case .planned(let session) = home.todayTraining {
            XCTAssertEqual(session.name, "Push")
        } else {
            XCTFail("la démo prévoit Push aujourd'hui")
        }

        let detail = ExerciseDetailModel(context: context, exerciseId: "ex-bench")
        await detail.load()
        XCTAssertNil(detail.progression.error)
        XCTAssertGreaterThan(detail.sessionCount, 0)
        XCTAssertFalse(detail.records.isEmpty)
        let technique = try XCTUnwrap(detail.technique(languages: ["fr"]))
        XCTAssertEqual(technique.steps.count, 4)
        XCTAssertEqual(technique.secondaryMuscles, ["triceps", "shoulders"])
        XCTAssertNotNil(detail.oneRepMaxChangeKg)
    }
}
