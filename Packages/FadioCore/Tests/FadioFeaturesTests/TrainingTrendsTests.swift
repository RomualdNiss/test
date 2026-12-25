import XCTest
@testable import FadioFeatures

/// La semaine par muscle, les muscles oubliés et les charges qui ne montent plus.
@MainActor
final class TrainingTrendsTests: XCTestCase {
    private let today = DayKey("2026-12-17")!

    /// Des séances espacées, de la plus ancienne à la plus récente : (jours avant aujourd'hui, charge, répétitions).
    private func trend(_ list: [(Int, Double, Int)], equipment: String? = "barbell") -> LoadTrend? {
        LoadTrend.read(list.map { LoadEffort(day: today.adding(days: -$0.0), weightKg: $0.1, reps: $0.2) }, equipment: equipment, today: today)
    }

    // MARK: Charge qui stagne

    func testStableLoadAsksForALittleMoreFirst() async throws {
        let stable = try XCTUnwrap(trend([(15, 77.5, 8), (12, 80, 8), (8, 80, 8), (4, 80, 7)]))
        XCTAssertEqual(stable, LoadTrend(kind: .push, sessions: 3, stalledKg: 80, lighterKg: 72.5, heavierKg: 81.25, reps: 8))
        XCTAssertEqual(trend([(12, 22, 8), (8, 22, 8), (4, 22, 8)], equipment: "dumbbell")?.heavierKg, 24)

        XCTAssertNil(trend([(8, 80, 8), (4, 80, 8)]), "deux séances ne suffisent pas")
        XCTAssertNil(trend([(12, 80, 6), (8, 80, 7), (4, 80, 8)]), "une répétition de plus est un progrès")
        XCTAssertNil(trend([(12, 80, 8), (8, 80, 8), (4, 82.5, 6)]), "la charge vient de monter")
        XCTAssertNil(trend([(60, 80, 8), (50, 80, 8), (4, 80, 8)]), "trop vieux pour compter")
        XCTAssertNil(trend([(4, 80, 8), (4, 80, 8), (4, 80, 8)]), "le même jour ne compte qu'une fois")
        XCTAssertNil(trend([(12, 30, 8), (8, 30, 8), (4, 30, 8)], equipment: "assisted"))
    }

    func testLongStallAsksForAChange() async {
        XCTAssertEqual(trend([(16, 80, 8), (12, 80, 8), (8, 80, 8), (4, 80, 8)])?.kind, .push)
        XCTAssertEqual(trend([(20, 80, 8), (16, 80, 8), (12, 80, 7), (8, 80, 8), (4, 80, 8)])?.kind, .change)
    }

    func testOnlyVisibleFatigueAsksForALighterWorkout() async {
        XCTAssertEqual(trend([(12, 80, 8), (8, 80, 7), (4, 80, 6)])?.kind, .tired, "les répétitions baissent")
        XCTAssertEqual(trend([(12, 80, 8), (8, 80, 5), (4, 80, 6)])?.kind, .push, "elles remontent")

        func rated(_ efforts: [Double?]) -> LoadTrend.Kind? {
            let list = efforts.enumerated().map { LoadEffort(day: today.adding(days: $0.offset * 3 - 10), weightKg: 80, reps: 8, rpe: $0.element) }
            return LoadTrend.read(list, equipment: "barbell", today: today)?.kind
        }
        XCTAssertEqual(rated([9, 10, 9]), .tired, "au maximum à chaque fois")
        XCTAssertEqual(rated([9, 7, 9]), .push)
        XCTAssertEqual(rated([9, nil, 10]), .push, "un effort non noté ne prouve rien")
    }

    func testLighterLoadFollowsTheEquipment() async {
        XCTAssertEqual(LoadTrend.lighterKg(than: 22, equipment: "dumbbell"), 20)
        XCTAssertEqual(LoadTrend.lighterKg(than: 4, equipment: "dumbbell"), 3, "toujours au moins un pas de moins")
        XCTAssertNil(LoadTrend.lighterKg(than: 2.5, equipment: "barbell"))
    }

    func testAfterTheLighterWorkoutWeGoBackUp() async {
        let back = trend([(16, 80, 8), (12, 80, 7), (8, 80, 6), (4, 72.5, 10)])
        XCTAssertEqual(back?.kind, .comeBack)
        XCTAssertEqual(back?.stalledKg, 80)
        XCTAssertNil(trend([(16, 80, 8), (12, 80, 7), (8, 80, 6), (4, 40, 10)]), "moitié moins : ce n'est pas une séance allégée")
        XCTAssertNil(trend([(16, 80, 8), (12, 80, 8), (8, 80, 8), (4, 72.5, 10)]), "sans fatigue, on n'avait rien conseillé de plus léger")
        XCTAssertNil(trend([(20, 80, 8), (16, 80, 7), (12, 80, 6), (8, 72.5, 10), (4, 80, 8)]), "revenu : on repart de zéro")
    }

    func testSuggestionFollowsTheAdviceButNeverHidesProgress() async throws {
        let range = SetTarget(sets: 3, repRangeMin: 6, repRangeMax: 10)
        var previous = LivePrevious(weightKg: 80, reps: 8)
        previous.trend = LoadTrend(kind: .push, sessions: 3, stalledKg: 80, lighterKg: 72.5, heavierKg: 81.25, reps: 8)
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: nil), LoadSuggestion(weightKg: 80, reps: 9, reason: .addRep))
        previous.trend?.kind = .change
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: range)?.weightKg, 80)
        previous.trend?.kind = .tired
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: range), LoadSuggestion(weightKg: 72.5, reps: 8, reason: .lighter))
        previous.reps = 10
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: range)?.reason, .topOfRange, "haut de la fourchette : on alourdit")
        previous.trend?.kind = .comeBack
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: range), LoadSuggestion(weightKg: 80, reps: 8, reason: .comeBack))
        previous.trend = nil
        XCTAssertEqual(LoadSuggestion.next(after: previous, target: nil)?.reason, .repeatLast)

        let old = try JSONDecoder().decode(LivePrevious.self, from: Data(#"{"weightKg":80,"reps":8}"#.utf8))
        XCTAssertNil(old.trend, "une séance gardée avant ce champ se relit")
    }

    func testLastTimeKeepsTheRepsOfTheHeaviestSet() async throws {
        let json = #"{"points":[{"date":"2026-12-10","bestWeightKg":80,"bestReps":15,"sets":[{"weightKg":40,"reps":15,"isWarmup":true},{"weightKg":80,"reps":6},{"weightKg":60,"reps":12}]}]}"#
        let progression = try JSONCoding.decoder.decode(ExerciseProgression.self, from: Data(json.utf8))
        let previous = try XCTUnwrap(LivePrevious(progression, excluding: nil))
        XCTAssertEqual(previous.weightKg, 80)
        XCTAssertEqual(previous.reps, 6)
    }

    /// Un programme avec du développé couché, et trois séances passées à 80 kg.
    private func previewContext(reps: [Int]) throws -> FadioContext {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(#"""
        {"routine":{"id":"r1","name":"PPL","days":[{"id":"d1","name":"Push","exercises":[
          {"id":"re1","exerciseId":"bench","orderIndex":0,"targetSets":3,"repRangeMin":6,"repRangeMax":10,
           "exercise":{"id":"bench","name":"Développé couché","category":"strength","equipment":"barbell"}}]}]}}
        """#))
        api.on(.get, "/workouts/progression/exercises/bench",
               .success(#"{"points":[{"sessionId":"c","date":"2026-12-11","bestWeightKg":80,"bestReps":\#(reps[2])}]}"#))
        let sessions = zip(["2026-12-04", "2026-12-08", "2026-12-11"], reps).map { day, count in
            #"{"id":"\#(day)","entryDate":"\#(day)","status":"completed","exercises":[{"id":"e","exerciseId":"bench","exercise":{"id":"bench","name":"Développé couché","equipment":"barbell"},"sets":[{"id":"1","reps":\#(count),"weightKg":80,"completed":true}]}]}"#
        }.joined(separator: ",")
        api.on(.get, "/workouts/sessions", .success(#"{"sessions":[\#(sessions)]}"#))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z"))
        return makeContext(api: api, writer: RecordingWriter(), now: now)
    }

    func testPreviewOffersTheLighterWorkoutWithoutApplyingIt() async throws {
        let start = WorkoutStart.routineDay(routineId: "r1", dayId: "d1", name: "Push")
        let preview = WorkoutPreviewModel(context: try previewContext(reps: [8, 7, 6]), start: start)
        await preview.load()
        let bench = try XCTUnwrap(preview.exercises.first)
        XCTAssertEqual(preview.stalls[bench.id]?.kind, .tired)
        XCTAssertEqual(preview.weightKg(of: bench), 80, "proposé, pas imposé")
        preview.toggleLighter(bench)
        XCTAssertTrue(preview.isLighter(bench))
        XCTAssertEqual(preview.preparation?.items.first?.weightKg, 72.5)
        preview.toggleLighter(bench)
        XCTAssertEqual(preview.weightKg(of: bench), 80)

        let stable = WorkoutPreviewModel(context: try previewContext(reps: [8, 8, 8]), start: start)
        await stable.load()
        let same = try XCTUnwrap(stable.exercises.first)
        XCTAssertEqual(stable.stalls[same.id]?.kind, .push)
        stable.toggleLighter(same)
        XCTAssertEqual(stable.weightKg(of: same), 80, "sans fatigue, rien de plus léger à prendre")
    }

    func testLiveWorkoutReadsTheTrendOnce() async throws {
        let engine = LiveWorkoutModel(context: try previewContext(reps: [8, 7, 6]), store: MemoryLiveWorkoutStore(), deviceId: "iphone-test")
        await engine.start(.empty(name: nil))
        await engine.addExercise(Exercise(id: "bench", name: "Développé couché", category: "strength", equipment: "barbell"))
        XCTAssertEqual(engine.state?.exercises.first?.previous?.trend?.kind, .tired)
        XCTAssertEqual(engine.state?.exercises.first?.sets.first?.weightKg, 80, "la charge de la dernière fois reste")
    }

    // MARK: Semaine par muscle

    private func session(_ id: String, daysAgo: Int, _ muscles: [String], kg: Double = 50) throws -> WorkoutSession {
        let day = today.adding(days: -daysAgo).rawValue
        let exercises = muscles.map { muscle in
            #"{"id":"\#(id)-\#(muscle)","exerciseId":"x-\#(muscle)","exercise":{"id":"x-\#(muscle)","name":"\#(muscle)","category":"strength","primaryMuscles":["\#(muscle)"]},"sets":[{"id":"1","reps":8,"weightKg":\#(kg),"completed":true},{"id":"2","reps":8,"weightKg":\#(kg),"completed":true}]}"#
        }.joined(separator: ",")
        let json = #"{"id":"\#(id)","entryDate":"\#(day)","status":"completed","exercises":[\#(exercises)]}"#
        return try JSONCoding.decoder.decode(WorkoutSession.self, from: Data(json.utf8))
    }

    func testWeekCountsSevenDaysAndNamesWhatWasForgotten() async throws {
        let week = MuscleWeek(sessions: [
            try session("a", daysAgo: 0, ["chest", "triceps"]), try session("b", daysAgo: 6, ["chest", "back", "biceps", "shoulders"]),
            try session("c", daysAgo: 9, ["quads", "hamstrings"]), try session("d", daysAgo: 12, ["glutes", "abs"]),
        ], today: today)
        XCTAssertEqual(week.shares.first?.group, .chest)
        XCTAssertEqual(week.shares.first?.sets, 4)
        XCTAssertFalse(week.shares.contains { $0.group == .quads }, "il y a 9 jours : hors de la semaine")
        XCTAssertEqual(week.neglected, [NeglectedMuscle(group: .core, days: 12), NeglectedMuscle(group: .legs, days: 9)],
                       "les jambes en une ligne ; les mollets, jamais vus, attendent quatre semaines d'historique")
    }

    func testNeverTrainedMusclesNeedHistoryAndAnEmptyWeekStaysQuiet() async throws {
        let long = MuscleWeek(sessions: [try session("a", daysAgo: 1, ["chest"]), try session("b", daysAgo: 30, ["chest", "back"])], today: today)
        XCTAssertEqual(long.neglected.count, 3)
        XCTAssertEqual(long.neglected.first, NeglectedMuscle(group: .back, days: 30))
        XCTAssertNil(long.neglected.last?.days)

        let quiet = MuscleWeek(sessions: [try session("a", daysAgo: 10, ["chest"])], today: today)
        XCTAssertTrue(quiet.shares.isEmpty)
        XCTAssertTrue(quiet.neglected.isEmpty)
    }

    func testStalledExercisesComeFromTheSessions() async throws {
        let list = StalledExercise.list([
            try session("a", daysAgo: 2, ["chest"]), try session("b", daysAgo: 9, ["chest", "back"]), try session("c", daysAgo: 16, ["chest"]),
        ], today: today)
        XCTAssertEqual(list.map(\.exerciseId), ["x-chest"])
        XCTAssertEqual(list.first?.trend.sessions, 3)
        XCTAssertEqual(list.first?.trend.lighterKg, 45)
    }

    func testDemoShowsTheWeekAndAStall() async throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z"))
        let home = TrainingHomeModel(context: DemoServer.context(now: now, timeZone: TimeZone(identifier: "Europe/Paris")!))
        await home.loadHistory()
        XCTAssertNil(home.history.error)
        XCTAssertFalse(try XCTUnwrap(home.muscleWeek).shares.isEmpty)
        XCTAssertEqual(home.stalls.first?.exerciseId, "ex-ohp")
        XCTAssertEqual(home.stalls.first?.trend.kind, .change, "la même charge depuis six semaines")
    }
}
