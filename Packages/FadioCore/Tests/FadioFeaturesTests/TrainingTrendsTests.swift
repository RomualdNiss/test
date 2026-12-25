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

    func testThreeWorkoutsWithoutProgressAreAStall() async throws {
        let stalled = try XCTUnwrap(trend([(15, 77.5, 8), (12, 80, 8), (8, 80, 8), (4, 80, 7)]))
        XCTAssertEqual(stalled, LoadTrend(kind: .stalled, sessions: 3, stalledKg: 80, lighterKg: 72.5, reps: 8))
        XCTAssertEqual(stalled.nextKg, 72.5)

        XCTAssertNil(trend([(8, 80, 8), (4, 80, 8)]), "deux séances ne suffisent pas")
        XCTAssertNil(trend([(12, 80, 6), (8, 80, 7), (4, 80, 8)]), "une répétition de plus est un progrès")
        XCTAssertNil(trend([(12, 80, 8), (8, 80, 8), (4, 82.5, 6)]), "la charge vient de monter")
        XCTAssertNil(trend([(60, 80, 8), (50, 80, 8), (4, 80, 8)]), "trop vieux pour compter")
        XCTAssertNil(trend([(4, 80, 8), (4, 80, 8), (4, 80, 8)]), "le même jour ne compte qu'une fois")
        XCTAssertNil(trend([(12, 30, 8), (8, 30, 8), (4, 30, 8)], equipment: "assisted"))
    }

    func testLighterLoadFollowsTheEquipment() async {
        XCTAssertEqual(LoadTrend.lighterKg(than: 22, equipment: "dumbbell"), 20)
        XCTAssertEqual(LoadTrend.lighterKg(than: 4, equipment: "dumbbell"), 3, "toujours au moins un pas de moins")
        XCTAssertNil(LoadTrend.lighterKg(than: 2.5, equipment: "barbell"))
    }

    func testAfterTheLighterWorkoutWeGoBackUp() async {
        let back = trend([(16, 80, 8), (12, 80, 8), (8, 80, 8), (4, 72.5, 10)])
        XCTAssertEqual(back?.kind, .comeBack)
        XCTAssertEqual(back?.nextKg, 80)
        XCTAssertNil(trend([(16, 80, 8), (12, 80, 8), (8, 80, 8), (4, 40, 10)]), "moitié moins : ce n'est pas une séance allégée")
        XCTAssertNil(trend([(20, 80, 8), (16, 80, 8), (12, 80, 8), (8, 72.5, 10), (4, 80, 8)]), "revenu : on repart de zéro")
    }

    func testSuggestionFollowsTheStallButNeverHidesProgress() async throws {
        let range = SetTarget(sets: 3, repRangeMin: 6, repRangeMax: 10)
        var previous = LivePrevious(weightKg: 80, reps: 8)
        previous.trend = LoadTrend(kind: .stalled, sessions: 3, stalledKg: 80, lighterKg: 72.5, reps: 8)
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
        let previous = try XCTUnwrap(LivePrevious(progression, excluding: nil, today: today))
        XCTAssertEqual(previous.weightKg, 80)
        XCTAssertEqual(previous.reps, 6)
    }

    func testPreviewOffersTheLighterWorkoutWithoutApplyingIt() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines/r1", .success(#"""
        {"routine":{"id":"r1","name":"PPL","days":[{"id":"d1","name":"Push","exercises":[
          {"id":"re1","exerciseId":"bench","orderIndex":0,"targetSets":3,"repRangeMin":6,"repRangeMax":10,
           "exercise":{"id":"bench","name":"Développé couché","category":"strength","equipment":"barbell"}}]}]}}
        """#))
        api.on(.get, "/workouts/progression/exercises/bench", .success(#"""
        {"exercise":{"id":"bench","name":"Développé couché","equipment":"barbell"},"points":[
          {"sessionId":"a","date":"2026-12-04","bestWeightKg":80,"bestReps":8},
          {"sessionId":"b","date":"2026-12-08","bestWeightKg":80,"bestReps":8},
          {"sessionId":"c","date":"2026-12-11","bestWeightKg":80,"bestReps":8}]}
        """#))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z"))
        let preview = WorkoutPreviewModel(context: makeContext(api: api, writer: RecordingWriter(), now: now),
                                          start: .routineDay(routineId: "r1", dayId: "d1", name: "Push"))
        await preview.load()
        let bench = try XCTUnwrap(preview.exercises.first)
        XCTAssertEqual(preview.stalls[bench.id]?.lighterKg, 72.5)
        XCTAssertEqual(preview.weightKg(of: bench), 80, "proposé, pas imposé")
        preview.toggleLighter(bench)
        XCTAssertTrue(preview.isLighter(bench))
        XCTAssertEqual(preview.weightKg(of: bench), 72.5)
        XCTAssertEqual(preview.preparation?.items.first?.weightKg, 72.5)
        preview.toggleLighter(bench)
        XCTAssertEqual(preview.weightKg(of: bench), 80)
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
        XCTAssertEqual(home.stalls.first?.trend.lighterKg, 20)
    }
}
