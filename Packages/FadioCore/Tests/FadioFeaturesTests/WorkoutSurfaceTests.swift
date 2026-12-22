import XCTest
@testable import FadioFeatures

private let now = Date(timeIntervalSince1970: 1_797_440_000)

private let texts = LiveSessionCard.Texts(
    detail: { set, number, count in "\(number)/\(count) · \(set.reps ?? 0)" },
    next: { exercise, set in "\(exercise.name) · \(set.reps ?? 0)" },
    allDone: "fini", defaultName: "Séance")

private func exercise(_ id: String, reps: Int, sets: Int = 2, done: Int = 0, group: String? = nil) -> LiveExercise {
    LiveExercise(id: id, exerciseId: id, name: id.uppercased(), restSec: 90, supersetGroup: group,
                 sets: (0..<sets).map { LiveSet(id: "\(id)-\($0)", weightKg: 10, reps: reps, completed: $0 < done) })
}

private func state(_ exercises: [LiveExercise], current: String? = nil, rest: RestTimer? = nil, pausedAt: Date? = nil,
                   pausedTotal: TimeInterval = 0) -> LiveWorkoutState {
    LiveWorkoutState(sessionId: "s", name: "Push", day: DayKey("2026-12-16")!, startedAt: now.addingTimeInterval(-600),
                     pausedAt: pausedAt, pausedTotal: pausedTotal, exercises: exercises, currentExerciseID: current, rest: rest)
}

/// Ce que montrent l'écran verrouillé, l'îlot et le widget Séance.
final class WorkoutSurfaceTests: XCTestCase {
    func testTrisetCardShowsTheRoundAndWhatComesNext() {
        let card = LiveSessionCard(state: state([exercise("a", reps: 8, done: 1, group: "g"), exercise("b", reps: 10, group: "g"),
                                                 exercise("c", reps: 12, group: "g")], current: "b"), now: now, texts: texts)
        XCTAssertEqual(card.title, "B")
        XCTAssertEqual(card.detail, "1/2 · 10")
        XCTAssertEqual(card.next, "C · 12")
        XCTAssertEqual(card.reps, 10)
        XCTAssertEqual(card.pills, [.init(letter: "A", isDone: true, isCurrent: false), .init(letter: "B", isDone: false, isCurrent: true),
                                    .init(letter: "C", isDone: false, isCurrent: false)])
        XCTAssertEqual(card.roundNumber, 1)
        XCTAssertEqual(card.roundTotal, 2)
        XCTAssertEqual(card.completedSets, 1)
        XCTAssertEqual(card.fraction, 1.0 / 6, accuracy: 0.001)
    }

    func testClockSkipsPausesAndStopsWhilePaused() {
        let running = LiveSessionCard(state: state([exercise("a", reps: 8)], pausedTotal: 120), now: now, texts: texts)
        XCTAssertEqual(running.clockStart, now.addingTimeInterval(-480), "10 min dont 2 de pause : 8 min au chrono")
        XCTAssertNil(running.pausedElapsed)
        XCTAssertNil(running.pills, "pas de pastilles hors superset")

        let rest = RestTimer(startedAt: now, endsAt: now.addingTimeInterval(60))
        let paused = LiveSessionCard(state: state([exercise("a", reps: 8)], rest: rest, pausedAt: now.addingTimeInterval(-60)), now: now, texts: texts)
        XCTAssertNil(paused.clockStart)
        XCTAssertEqual(paused.pausedElapsed, 540)
        XCTAssertNil(paused.restEndsAt, "le repos est suspendu pendant la pause")
    }

    func testRestEndsOnItsOwn() {
        let rest = RestTimer(startedAt: now, endsAt: now.addingTimeInterval(60))
        let card = LiveSessionCard(state: state([exercise("a", reps: 8, done: 1)], rest: rest), now: now, texts: texts)
        XCTAssertTrue(card.isResting(at: now.addingTimeInterval(59)))
        XCTAssertFalse(card.isResting(at: now.addingTimeInterval(60)))
        XCTAssertNil(card.withoutRest.restEndsAt)
        XCTAssertEqual(card.withoutRest.title, card.title)
        let late = LiveSessionCard(state: state([exercise("a", reps: 8, done: 1)], rest: rest), now: now.addingTimeInterval(61), texts: texts)
        XCTAssertNil(late.restEndsAt)
    }

    func testAllDoneThenSummary() {
        let done = state([exercise("a", reps: 8, done: 2)], pausedTotal: 60)
        let card = LiveSessionCard(state: done, now: now, texts: texts)
        XCTAssertEqual(card.title, "Push")
        XCTAssertEqual(card.detail, "fini")
        XCTAssertNil(card.reps)
        XCTAssertNil(card.summary)
        let finished = LiveSessionCard(finished: done, now: now, texts: texts)
        XCTAssertEqual(finished.summary, .init(durationSec: 540, sets: 2, volumeKg: 160))
        XCTAssertNil(finished.clockStart)
    }

    // MARK: Prochaine séance

    private let routines = #"{"routines":[{"id":"r1","name":"PPL","days":[{"id":"d1","name":"Push","dayIndex":0,"exercises":[{"id":"x1","exerciseId":"a","targetSets":4},{"id":"x2","exerciseId":"b","targetSets":3}]},{"id":"d2","name":"Pull","dayIndex":1,"exercises":[{"id":"x3","exerciseId":"c","targetSets":3}]}]}]}"#

    func testNextWorkoutFollowsTheProgramAndSaysWhatIsDone() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines", .success(routines))
        api.on(.get, "/workouts/sessions", .success(#"{"sessions":[{"id":"s1","name":"Push","status":"completed","entryDate":"2026-12-16","sourceRoutineId":"r1","sourceRoutineDayId":"d1"}]}"#))
        let context = makeContext(api: api)
        let loaded = await NextWorkoutLoader.load(context: context)
        let next = try XCTUnwrap(loaded?.next)
        XCTAssertEqual(next, NextWorkout(name: "Pull", exerciseCount: 1, setCount: 3, doneTodayName: "Push", isDoneToday: true))
    }

    func testPlannedSessionTakesItsCountsFromTheProgramDay() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines", .success(routines))
        api.on(.get, "/workouts/sessions", .success(#"{"sessions":[{"id":"s1","name":"Push lourd","status":"planned","entryDate":"2026-12-16","sourceRoutineDayId":"d1"}]}"#))
        let loaded = await NextWorkoutLoader.load(context: makeContext(api: api))
        XCTAssertEqual(loaded?.next, NextWorkout(name: "Push lourd", exerciseCount: 2, setCount: 7))
    }

    func testWithoutProgramTheNextWorkoutIsFree() async {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines", .success(#"{"routines":[]}"#))
        let free = await NextWorkoutLoader.load(context: makeContext(api: api))
        XCTAssertEqual(free?.next, NextWorkout(name: nil))
        let offline = await NextWorkoutLoader.load(context: makeContext(api: FakeAPI()))
        XCTAssertNil(offline)
    }

    func testLauncherStartsTheProgramDayShownByTheWidget() async {
        let api = FakeAPI()
        api.on(.get, "/workouts/routines", .success(routines))
        api.on(.get, "/workouts/sessions", .success(#"{"sessions":[]}"#))
        let choice = await WorkoutLauncher.choose(context: makeContext(api: api))
        XCTAssertEqual(choice, .start(.routineDay(routineId: "r1", dayId: "d1", name: "Push")))
    }

    // MARK: Instantané du widget

    func testStoreKeepsBothPartsAndTellsWhenSomethingChanged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-workout-widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WorkoutWidgetStore(directory: folder)
        XCTAssertNil(store.load())
        let card = LiveSessionCard(state: state([exercise("a", reps: 8)], pausedTotal: 0.123456), now: now, texts: texts)
        XCTAssertTrue(store.update { $0.live = card; $0.sessionName = "Push" })
        XCTAssertFalse(store.update { $0.live = card }, "rien de neuf : pas de widget à redessiner")
        XCTAssertTrue(store.update { $0.next = NextWorkout(name: "Pull") })
        XCTAssertEqual(store.load()?.live, card)
        XCTAssertEqual(store.load()?.next?.name, "Pull")
        store.clear()
        XCTAssertNil(store.load())
    }

    func testDoneTodayIsForgottenTheNextDay() {
        let snapshot = WorkoutWidgetSnapshot(next: NextWorkout(name: "Pull", doneTodayName: "Push", isDoneToday: true),
                                             nextDay: DayKey("2026-12-16")!, timeZoneID: "Europe/Paris")
        XCTAssertEqual(snapshot.next(at: now)?.isDoneToday, true)
        XCTAssertEqual(snapshot.next(at: now.addingTimeInterval(86_400)), NextWorkout(name: "Pull"))
    }

    func testSnapshotCarriesTheThreeMacros() throws {
        let json = #"{"date":"2026-12-16","entry":{"p":120,"c":180,"f":50},"goals":{"macros":{"proteinGoal":160,"carbsGoal":240,"fatGoal":0}}}"#
        let summary = try JSONCoding.decoder.decode(DaySummary.self, from: Data(json.utf8))
        let snapshot = WidgetSnapshot(summary: summary, fallbackDay: DayKey("2026-12-16")!, timeZone: TimeZone(identifier: "Europe/Paris")!,
                                      now: now, hour: 15)
        XCTAssertEqual(snapshot.carbsGrams, 180)
        XCTAssertEqual(snapshot.fatGrams, 50)
        XCTAssertEqual(snapshot.carbsFraction, 0.75)
        XCTAssertNil(snapshot.fatFraction, "pas d'objectif : pas de jauge")
    }
}
