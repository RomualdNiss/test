import XCTest
@testable import FadioFeatures

func todayDecode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
    try! JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

final class TodayRulesTests: XCTestCase {
    private func issue(_ id: String, severity: String? = nil) -> DataQualityIssue {
        todayDecode(DataQualityIssue.self, #"{"id":"\#(id)","severity":\#(severity.map { "\"\($0)\"" } ?? "null"),"title":"Pesée aberrante","status":"open"}"#)
    }

    private func insight(_ id: String) -> Insight {
        todayDecode(Insight.self, #"{"id":"\#(id)","periodType":"weekly","periodStart":"2026-12-07"}"#)
    }

    func testResumeBeatsEverything() {
        let input = NowInput(hour: 8, isoWeekday: 1, inProgress: SessionRef(id: "s", name: "Push"), pendingDraftIDs: ["d"])
        XCTAssertEqual(NowRules.pick(input), .resumeWorkout(SessionRef(id: "s", name: "Push")))
    }

    func testDraftThenMorningWeighIn() {
        XCTAssertEqual(NowRules.pick(NowInput(hour: 8, isoWeekday: 3, pendingDraftIDs: ["d1", "d2"])), .reviewDraft(id: "d1"))
        XCTAssertEqual(NowRules.pick(NowInput(hour: 8, isoWeekday: 3)), .weighIn)
        // Après 11 h, plus de pesée du matin.
        XCTAssertEqual(NowRules.pick(NowInput(hour: 12, isoWeekday: 3, hasWeightToday: false)), .logMeal(slotKey: "lunch"))
    }

    func testMealOfTheMomentThenPlannedWorkout() {
        let planned = SessionRef(id: "p", name: "Jambes")
        XCTAssertEqual(NowRules.pick(NowInput(hour: 9, isoWeekday: 3, planned: planned, hasWeightToday: true)),
                       .logMeal(slotKey: "breakfast"))
        XCTAssertEqual(NowRules.pick(NowInput(hour: 9, isoWeekday: 3, planned: planned, hasWeightToday: true,
                                              loggedSlotKeys: ["breakfast"])),
                       .plannedWorkout(planned))
        // Trop tard pour la séance : on passe à la suite.
        XCTAssertEqual(NowRules.pick(NowInput(hour: 23, isoWeekday: 3, planned: planned, hasWeightToday: true)), .allDone)
    }

    func testWaterBehindUsesServerRemaining() {
        let input = NowInput(hour: 16, isoWeekday: 3, hasWeightToday: true, loggedSlotKeys: ["snack"],
                             waterLiters: 0.5, waterGoalLiters: 2.5, waterRemainingLiters: 2.0)
        XCTAssertEqual(NowRules.pick(input), .drinkWater(remainingLiters: 2.0))

        var onTrack = input
        onTrack.waterLiters = 1.6
        XCTAssertEqual(NowRules.pick(onTrack), .allDone)

        var onTarget = input
        onTarget.hydrationOnTarget = true
        XCTAssertEqual(NowRules.pick(onTarget), .allDone)
    }

    func testExpectedWaterIsSpreadOverTheDay() {
        XCTAssertEqual(NowRules.expectedWater(goal: 2.6, hour: 7), 0)
        XCTAssertEqual(NowRules.expectedWater(goal: 2.6, hour: 21), 2.6, accuracy: 0.0001)
        XCTAssertEqual(NowRules.expectedWater(goal: 2.6, hour: 23), 2.6, accuracy: 0.0001)
        XCTAssertEqual(NowRules.expectedWater(goal: 2.6, hour: 14), 1.2, accuracy: 0.0001)
    }

    func testDataIssuesAndMondayInsight() {
        let base = NowInput(hour: 15, isoWeekday: 1, hasWeightToday: true, loggedSlotKeys: ["snack"])

        // Seule une incohérence grave, que l'utilisateur peut corriger, prend la carte « Maintenant ».
        var critical = base
        critical.openIssues = [issue("low"), issue("warn", severity: "warning"), issue("hi", severity: "critical")]
        critical.latestWeeklyInsight = insight("i1")
        XCTAssertEqual(NowRules.pick(critical), .dataIssue(id: "hi", title: "Pesée aberrante"))

        var monday = base
        monday.latestWeeklyInsight = insight("i1")
        monday.openIssues = [issue("low"), issue("warn", severity: "warning")]
        XCTAssertEqual(NowRules.pick(monday), .weeklyInsight(id: "i1", periodStart: DayKey("2026-12-07")))

        // Une incohérence ordinaire n'est pas une alerte : rien d'autre à faire, c'est « tout est fait ».
        monday.seenInsightIDs = ["i1"]
        XCTAssertEqual(NowRules.pick(monday), .allDone)

        // Une synchro en retard est l'affaire de l'app, même grave.
        var system = base
        system.openIssues = [todayDecode(DataQualityIssue.self, #"{"id":"s","issueType":"missing_sync","audience":"system","severity":"critical"}"#)]
        XCTAssertEqual(NowRules.pick(system), .allDone)

        var tuesday = base
        tuesday.isoWeekday = 2
        tuesday.latestWeeklyInsight = insight("i1")
        XCTAssertEqual(NowRules.pick(tuesday), .allDone)
    }

    func testFeedOrdersMealsBySlotAndShowsEmptySlots() {
        let meals = todayDecode(LenientList<Meal>.self, """
        [{"id":2,"mealSlotKey":"dinner","name":"Soir","items":[{"id":9,"kcal":600}]},
         {"id":1,"mealSlotKey":"breakfast","items":[{"id":7,"kcal":300},{"id":8,"kcal":100}]},
         {"id":3,"mealSlotKey":"late","items":[]}]
        """).items
        let entry = todayDecode(DayEntry.self, #"{"date":"2026-12-17","water":1.0,"weight":80.2,"steps":5000,"sleepHours":7.5}"#)
        let goals = todayDecode(DaySummary.Goals.self, #"{"hydration":2.5,"steps":8000}"#)
        let sessions = [WorkoutSession(id: "w", name: "Push", status: .completed), WorkoutSession(id: "x", status: .cancelled)]
        let feed = DayFeedBuilder.build(entry: entry, goals: goals, meals: meals, sessions: sessions,
                                        mealSlotKeys: ["breakfast", "lunch", "dinner"], extraWaterLiters: 0.25, weightOverride: nil)
        XCTAssertEqual(feed, [
            .meal(id: "1", slotKey: "breakfast", name: nil, kcal: 400, itemCount: 2),
            .emptySlot(slotKey: "lunch"),
            .meal(id: "2", slotKey: "dinner", name: "Soir", kcal: 600, itemCount: 1),
            .meal(id: "3", slotKey: "late", name: nil, kcal: nil, itemCount: 0),
            .workout(id: "w", name: "Push", status: "completed", durationSec: nil),
            .water(liters: 1.25, goalLiters: 2.5),
            .weight(kg: 80.2),
            .steps(5000, goal: 8000),
            .sleep(hours: 7.5),
        ])
    }

    func testRingReadsTheServerValues() {
        let summary = todayDecode(DaySummary.self, """
        {"date":"2026-12-17","entry":{"kcalIn":1500,"p":90,"c":150,"f":50},"energy":{"kcalIn":1520},
         "goals":{"kcalIn":2200,"kcalInAdaptiveBonus":120,"macros":{"proteinGoal":140,"carbsGoal":220,"fatGoal":70}},
         "status":{"kcalIn":{"status":"under","remaining":680}}}
        """)
        let ring = DayEnergy(summary: summary)
        XCTAssertEqual(ring.eaten, 1520)
        XCTAssertEqual(ring.goal, 2200)
        XCTAssertEqual(ring.remaining, 680)
        XCTAssertEqual(ring.adaptiveBonus, 120)
        XCTAssertEqual(ring.proteinValue, 90)
        XCTAssertEqual(ring.proteinGoal, 140)
        XCTAssertEqual(ring.fraction, 1520.0 / 2200.0, accuracy: 0.0001)
    }

    func testWeekBuilderSpreadsEntriesAndSessions() {
        let start = DayKey("2026-12-14")!
        let entries = todayDecode(LenientList<DayEntry>.self, """
        [{"date":"2026-12-14","kcalIn":2000,"weight":80.5},{"date":"2026-12-16","steps":9000,"balance":-300}]
        """).items
        let sessions = [
            WorkoutSession(id: "a", name: "Push", entryDate: "2026-12-14", status: .completed),
            WorkoutSession(id: "b", name: "Pull", entryDate: "2026-12-18", status: .planned),
            WorkoutSession(id: "c", name: "Autre semaine", entryDate: "2026-12-21", status: .planned),
        ]
        let days = WeekBuilder.build(weekStart: start, today: DayKey("2026-12-17")!, entries: entries, sessions: sessions)
        XCTAssertEqual(days.map(\.day.rawValue), ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"])
        XCTAssertEqual(days[0].kcalIn, 2000)
        XCTAssertEqual(days[0].weight, 80.5)
        XCTAssertEqual(days[0].completed, [SessionRef(id: "a", name: "Push")])
        XCTAssertEqual(days[2].balance, -300)
        XCTAssertEqual(days[4].planned, [SessionRef(id: "b", name: "Pull")])
        XCTAssertTrue(days[3].isToday)
        XCTAssertTrue(days[4].isFuture)
        XCTAssertFalse(days[1].hasData)
        let counts = WeekBuilder.workoutCounts(days)
        XCTAssertEqual(counts.done, 1)
        XCTAssertEqual(counts.planned, 1)
    }

    func testCelebrationsNeverRepeatAndSkipTheBacklog() {
        let unlocks = todayDecode(LooseList<BadgeUnlock>.self, """
        [{"id":"u2","badge":{"id":"b2","name":"Régulier"},"unlockedAt":"2026-12-16T10:00:00Z"},
         {"id":"u1","badge":{"id":"b1","name":"Premier pas"},"unlockedAt":"2026-12-15T10:00:00Z"},
         {"id":"old","badge":{"id":"b0","name":"Ancien"},"unlockedAt":"2026-10-01T10:00:00Z"}]
        """).items
        let now = ISO8601DateFormatter().date(from: "2026-12-17T08:00:00Z")!

        let first = CelebrationPicker.next(unlocks: unlocks, seen: [], initialized: false, now: now)
        XCTAssertNil(first.celebrate)
        XCTAssertEqual(Set(first.markSeen), ["u1", "u2", "old"])

        let later = CelebrationPicker.next(unlocks: unlocks, seen: ["old"], initialized: true, now: now)
        XCTAssertEqual(later.celebrate?.id, "u1")
        XCTAssertEqual(later.markSeen, ["u1"])

        let stale = CelebrationPicker.next(unlocks: unlocks, seen: ["u1", "u2"], initialized: true, now: now)
        XCTAssertNil(stale.celebrate)
        XCTAssertEqual(stale.markSeen, ["old"])
    }

    @MainActor
    func testMemoryKeepsIdsOnce() async {
        let memory = TodayMemory(store: InMemoryTodayStore())
        memory.addPendingDraft("d1")
        memory.addPendingDraft("d1")
        memory.addPendingDraft("d2")
        XCTAssertEqual(memory.pendingDraftIDs, ["d1", "d2"])
        memory.removePendingDraft("d1")
        XCTAssertEqual(memory.pendingDraftIDs, ["d2"])
        XCTAssertFalse(memory.celebrationsInitialized)
        memory.markCelebrated(["u1"])
        XCTAssertTrue(memory.celebrationsInitialized)
        XCTAssertEqual(memory.seenUnlockIDs, ["u1"])
        memory.markInsightSeen("i1")
        XCTAssertEqual(memory.seenInsightIDs, ["i1"])
    }

    func testInputHelpers() {
        XCTAssertEqual(WaterPresets.liters(fromMilliliters: "330"), 0.33)
        XCTAssertNil(WaterPresets.liters(fromMilliliters: "0"))
        XCTAssertNil(WaterPresets.liters(fromMilliliters: "9000"))
        XCTAssertEqual(WeightInput.kilograms(from: "82,45"), 82.45)
        XCTAssertNil(WeightInput.kilograms(from: "8"))
        XCTAssertTrue(RecoveryValues(sleepHours: 7, sleepQuality: 4).isValid)
        XCTAssertFalse(RecoveryValues(sleepHours: 30).isValid)
        XCTAssertFalse(RecoveryValues(mood: 9).isValid)
        XCTAssertTrue(RecoveryValues().isEmpty)
    }

    func testDraftPreviewReadsNameAndExercises() {
        let draft = todayDecode(ChatGPTDraft.self, """
        {"id":"d","fingerprint":"f","kind":"workout","payload":{"workout":{"name":"Push léger","exercises":[{"name":"Développé couché"},{"exercise":{"name":"Dips"}}]}}}
        """)
        let preview = DraftPreview(draft: draft)
        XCTAssertEqual(preview.title, "Push léger")
        XCTAssertEqual(preview.lines, ["Développé couché", "Dips"])
    }
}
