import XCTest
@testable import FadioFeatures

// Les trois lots des retours TestFlight : alertes de séance, rappels, liens de notification, photo de profil,
// séance relue (cardio, supersets), journal, badges, classement.

private let paris = TimeZone(identifier: "Europe/Paris")!
/// Jeudi 17 décembre 2026, 12 h à Paris.
private let noon = Date(timeIntervalSince1970: 1_797_505_200)

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}

final class WorkoutAlertPlanTests: XCTestCase {
    private func plan(rest: RestTimer?, setID: String? = "s2", isTimed: Bool = false, isPaused: Bool = false,
                      previous: AnnouncedRest? = nil, preferences: WorkoutAlertPreferences = .init()) -> WorkoutAlertPlan {
        WorkoutAlertPlan(rest: rest, setID: setID, isTimed: isTimed, isPaused: isPaused, previous: previous,
                         preferences: preferences, now: noon)
    }

    func testRestThenNextSetThenIdle() {
        let ends = noon.addingTimeInterval(90)
        let result = plan(rest: RestTimer(startedAt: noon, endsAt: ends))
        XCTAssertEqual(result.restEnd, ends)
        XCTAssertEqual(result.nextSet, ends.addingTimeInterval(180))
        XCTAssertEqual(result.idle, noon.addingTimeInterval(45 * 60))
    }

    func testNudgeSurvivesTheEndOfTheRest() {
        let previous = AnnouncedRest(endsAt: noon.addingTimeInterval(-10), setID: "s2")
        XCTAssertEqual(plan(rest: nil, previous: previous).nextSet, noon.addingTimeInterval(170))
        XCTAssertNil(plan(rest: nil, setID: "s3", previous: previous).nextSet, "la série a été validée")
        XCTAssertNil(plan(rest: nil, previous: AnnouncedRest(endsAt: noon.addingTimeInterval(60), setID: "s2")).nextSet, "repos passé avant la fin")
    }

    func testNoAlertWhenPausedTimedOrOff() {
        let rest = RestTimer(startedAt: noon, endsAt: noon.addingTimeInterval(90))
        let paused = plan(rest: rest, isPaused: true)
        XCTAssertNil(paused.restEnd)
        XCTAssertNil(paused.nextSet)
        XCTAssertNotNil(paused.idle)
        XCTAssertNil(plan(rest: rest, isTimed: true).nextSet)
        XCTAssertNil(plan(rest: rest, setID: nil).nextSet)
        XCTAssertEqual(plan(rest: rest, preferences: .init(restEnd: false, nextSet: false, idle: false)), WorkoutAlertPlan())
    }
}

final class ReminderPlannerTests: XCTestCase {
    private let today = DayKey("2026-12-17")!

    private func plan(_ settings: ReminderSettings, facts: ReminderFacts? = nil, vacation: VacationSettings = .init()) -> [PlannedReminder] {
        ReminderPlanner.plan(settings: settings, vacation: vacation, facts: facts ?? ReminderFacts(today: today),
                             now: noon, timeZone: paris)
    }

    func testReferenceDateIsNoonInParis() {
        XCTAssertEqual(PlannedReminder(message: .lunch, day: today, minutes: 12 * 60).fireDate(in: paris), noon)
        XCTAssertEqual(ReminderPlanner.isoWeekday(today), 4)
    }

    func testWaterEveryDayUnlessDrunkToday() {
        let settings = ReminderSettings(enabled: [.water])
        XCTAssertEqual(plan(settings).count, 7)
        let drunk = ReminderFacts(today: today, waterLiters: 1.6, waterGoalLiters: 2)
        XCTAssertEqual(plan(settings, facts: drunk).first?.day, today.adding(days: 1))
        XCTAssertFalse(ReminderPlanner.hasDrunkEnough(liters: 1.4, goal: 2))
        XCTAssertFalse(ReminderPlanner.hasDrunkEnough(liters: nil, goal: 2))
    }

    func testMealsSkipWhatIsLoggedOrPast() {
        var settings = ReminderSettings(enabled: [.meals])
        settings.set(.lunch, minutes: 11 * 60)
        let today = plan(settings, facts: ReminderFacts(today: self.today, hasDinner: true)).filter { $0.day == self.today }
        XCTAssertTrue(today.isEmpty, "le déjeuner est passé, le dîner est noté")
        XCTAssertEqual(plan(settings).count, 13)
    }

    func testWorkoutOnChosenDaysOnly() {
        var settings = ReminderSettings(enabled: [.workout])
        for day in 1...5 { settings.toggleWorkoutDay(day) }
        XCTAssertTrue(plan(settings).isEmpty)
        settings.toggleWorkoutDay(4)
        let result = plan(settings, facts: ReminderFacts(today: today, workoutName: "Push"))
        XCTAssertEqual(result.map(\.message), [.workout(name: "Push")])
        XCTAssertEqual(result.first?.link, .training, "un rappel ouvre l'onglet, il ne démarre rien")
        XCTAssertTrue(plan(settings, facts: ReminderFacts(today: today, didWorkoutToday: true)).isEmpty)
    }

    func testWeeklyReportComesOnMonday() {
        let settings = ReminderSettings(enabled: [.reports])
        XCTAssertEqual(plan(settings).map(\.day.rawValue), ["2026-12-21"])
        XCTAssertTrue(plan(ReminderSettings(enabled: [])).isEmpty)
    }

    func testWeighInEveryThreeDays() {
        let settings = ReminderSettings(enabled: [.weighIn])
        let days = plan(settings, facts: ReminderFacts(today: today, lastWeighIn: today)).map(\.day.rawValue)
        XCTAssertEqual(days, ["2026-12-20", "2026-12-23"])
    }

    func testQuietHoursMoveLateReminders() {
        var settings = ReminderSettings(enabled: [.evening])
        settings.set(.evening, minutes: 23 * 60)
        XCTAssertEqual(plan(settings).first?.minutes, 21 * 60 + 45)
        settings.quietHours = false
        XCTAssertEqual(plan(settings).first?.minutes, 23 * 60)
        XCTAssertEqual(ReminderPlanner.awake(6 * 60), 8 * 60)
    }

    func testNothingWhileTrainingSoon() {
        var settings = ReminderSettings(enabled: [.water])
        settings.set(.water, minutes: 13 * 60)
        let first = plan(settings, facts: ReminderFacts(today: today, isTraining: true)).first
        XCTAssertEqual(first?.day, today.adding(days: 1))
    }

    func testIdentifiersAreUnique() {
        let all = plan(ReminderSettings(enabled: ReminderKind.allCases))
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertTrue(all.allSatisfy { $0.id.hasPrefix(PlannedReminder.idPrefix) })
        XCTAssertLessThanOrEqual(all.count, 60, "iOS n'en garde que 64")
    }

    func testOldSettingsStillDecode() throws {
        let old = try decode(ReminderSettings.self, #"{"enabled":["water","reports"],"quietHours":false}"#)
        XCTAssertEqual(old.enabled, [.water, .reports, .friends], "l'activité des amis s'allume une fois pour les anciens réglages")
        XCTAssertFalse(old.quietHours)
        XCTAssertEqual(old.minutes(for: .water), 15 * 60)
        XCTAssertEqual(old.workoutDays, [1, 2, 3, 4, 5])
    }

    func testFirstChoiceKeepsOnlyWhatWasAsked() {
        var both = ReminderSettings()
        both.choose(friends: true, reminders: true)
        XCTAssertEqual(both, ReminderSettings())
        var friends = ReminderSettings()
        friends.choose(friends: true, reminders: false)
        XCTAssertEqual(friends.enabled, [.friends])
        var reminders = ReminderSettings()
        reminders.choose(friends: false, reminders: true)
        XCTAssertEqual(reminders.enabled, [.water, .meals, .workout, .reports])
    }
}

final class NotificationLinkTests: XCTestCase {
    func testLocalRemindersUseTheirLink() {
        XCTAssertEqual(NotificationLink.link(userInfo: ["url": DeepLink.weight.url.absoluteString]), .weight)
        XCTAssertEqual(NotificationLink.link(DeepLink.startWorkout.url.absoluteString), .training)
        XCTAssertNil(NotificationLink.link("https://example.com"))
    }

    func testServerPushesOpenTheRightScreen() {
        XCTAssertEqual(NotificationLink.link(userInfo: ["type": "social_comment_received", "url": "/#social?post=p1", "postId": "p1"]), .post(id: "p1"))
        XCTAssertEqual(NotificationLink.link(userInfo: ["type": "friend_request_accepted", "url": "/#social"]), .friends)
        XCTAssertEqual(NotificationLink.link(userInfo: ["type": "weekly_report", "url": "/#/recap"]), .insight)
        XCTAssertNil(NotificationLink.link(userInfo: ["type": "test", "url": "/"]))
        XCTAssertNil(NotificationLink.link(userInfo: [:]))
    }

    func testPostLinkRoundTrips() {
        XCTAssertEqual(DeepLink(url: DeepLink.post(id: "Ab-12").url), .post(id: "Ab-12"))
        XCTAssertEqual(DeepLink.post(id: "p1").command(today: DayKey("2026-12-17")!), .present(.you(.comments(postId: "p1")), on: .social))
    }

    func testPushRegistrationBody() throws {
        let device = PushDevice(token: "ab", isSandbox: false, bundleId: "app", locale: "fr", kinds: .init(friends: true, reports: false))
        let request = try Endpoints.registerPush(device)
        XCTAssertEqual(request.path, "/push/apns/register")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.body)) as? [String: Any])
        XCTAssertEqual(object["environment"] as? String, "production")
        XCTAssertEqual((object["kinds"] as? [String: Bool]), ["friends": true, "reports": false])
        XCTAssertEqual(try Endpoints.unregisterPush(token: "ab").path, "/push/apns/unregister")
        XCTAssertFalse(try decode(PushRegistration.self, #"{"ok":true}"#).configured)
    }
}

final class PhotoCropTests: XCTestCase {
    func testImageAlwaysCoversTheSquare() {
        var crop = PhotoCrop()
        let image = CGSize(width: 2000, height: 1000)
        crop.move(to: CGSize(width: 900, height: 50), imageSize: image, side: 300)
        XCTAssertEqual(crop.offset.width, 150, accuracy: 0.001)
        XCTAssertEqual(crop.offset.height, 0, accuracy: 0.001)
        let rect = crop.drawRect(of: image, side: 300, target: 480)
        XCTAssertEqual(rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(rect.maxX, 960, accuracy: 0.001)
        XCTAssertEqual(rect.height, 480, accuracy: 0.001)
    }

    func testZoomIsBounded() {
        var crop = PhotoCrop()
        let image = CGSize(width: 1000, height: 1000)
        crop.zoom(to: 10, imageSize: image, side: 300)
        XCTAssertEqual(crop.scale, PhotoCrop.maxScale)
        crop.move(to: CGSize(width: 400, height: 0), imageSize: image, side: 300)
        crop.zoom(to: 0.2, imageSize: image, side: 300)
        XCTAssertEqual(crop.scale, 1)
        XCTAssertEqual(crop.offset.width, 0, accuracy: 0.001)
    }

    func testPreviewSizeKeepsProportions() {
        let size = PhotoCrop.previewSize(for: CGSize(width: 4000, height: 3200))
        XCTAssertEqual(size.width, 2000, accuracy: 0.001)
        XCTAssertEqual(size.height, 1600, accuracy: 0.001)
    }
}

final class DoneWorkoutTests: XCTestCase {
    /// Une séance telle que le vrai serveur la rend : durée dans `totals`, effort dans `intensityRpe`.
    private let json = """
    {"id":"s1","name":"Mixte","entryDate":"2026-12-16","status":"completed","endedAt":"2026-12-16T18:00:00Z",
     "totals":{"durationSec":3600},
     "exercises":[
      {"id":"e1","customName":"Développé","orderIndex":0,"restSecDefault":120,"sets":[
        {"id":"a","setIndex":1,"reps":8,"weightKg":80,"completed":true,"restSec":120,"intensityRpe":8},
        {"id":"b","setIndex":2,"reps":8,"weightKg":80,"completed":true,"restSec":150}]},
      {"id":"e2","customName":"Dips","orderIndex":1,"supersetGroup":"A","restSecDefault":90,"sets":[
        {"id":"c","setIndex":1,"reps":12,"weightKg":0,"completed":true}]},
      {"id":"e3","customName":"Course","orderIndex":2,"sets":[
        {"id":"d","setIndex":1,"reps":null,"weightKg":null,"completed":true,"durationSec":1500,"distanceKm":5,"avgHr":150,"caloriesBurned":320}]},
      {"id":"e4","customName":"Curl","orderIndex":3,"supersetGroup":"A","restSecDefault":90,"sets":[
        {"id":"f","setIndex":1,"reps":12,"weightKg":12,"completed":true}]}]}
    """

    func testRealServerFieldsAreRead() throws {
        let session = try decode(WorkoutSession.self, json)
        XCTAssertEqual(session.durationSec, 3600)
        XCTAssertEqual(session.finishedAt, "2026-12-16T18:00:00Z")
        XCTAssertEqual(session.sortedExercises[0].sortedSets[0].rpe, 8)
    }

    func testSupersetIsGroupedAndRestShownOnce() throws {
        let blocks = DoneWorkout.blocks(DoneWorkout.exercises(of: try decode(WorkoutSession.self, json)))
        XCTAssertEqual(blocks.map { $0.members.map(\.exercise.name) }, [["Développé"], ["Dips", "Curl"], ["Course"]])
        XCTAssertEqual(blocks[1].members.map(\.letter), ["A", "B"])
        XCTAssertEqual(blocks[1].roundRestSec, 90)
        let bench = blocks[0].members[0].exercise
        XCTAssertNil(bench.sharedRestSec, "deux repos différents : dits sur chaque série")
        XCTAssertEqual(bench.sets.map { bench.rest(of: $0) }, [120, 150])
        XCTAssertNil(blocks[1].members[0].exercise.sets[0].weightKg, "0 kg : poids du corps")
    }

    func testCardioHasPaceAndNoReps() throws {
        let session = try decode(WorkoutSession.self, json)
        let run = try XCTUnwrap(DoneWorkout.exercises(of: session).first { $0.name == "Course" }?.sets.first)
        XCTAssertTrue(run.isTimed)
        XCTAssertEqual(run.paceSecPerKm, 300)
        let totals = WorkoutTotals(session: session)
        XCTAssertEqual(totals.cardio?.distanceKm, 5)
        XCTAssertEqual(totals.cardio?.paceSecPerKm, 300)
        XCTAssertEqual(totals.cardio?.avgHr, 150)
        XCTAssertEqual(totals.calories, 320)
        XCTAssertFalse(totals.isCardioOnly)
    }

    func testPlankIsNotCardio() throws {
        let session = try decode(WorkoutSession.self, """
        {"id":"s","exercises":[{"id":"e","sets":[{"id":"a","durationSec":60,"completed":true}]}]}
        """)
        let totals = WorkoutTotals(session: session)
        XCTAssertNil(totals.cardio)
        XCTAssertEqual(totals.completedSets, 1)
    }

    func testSharedWorkoutKeepsGroups() throws {
        let detail = try decode(SharedWorkoutDetail.self, """
        {"postId":"p","session":{"name":"Jambes","totals":{"durationSec":3480},"exercises":[
          {"name":"Fentes","supersetGroup":"B","restSecDefault":60,"sets":[{"reps":12,"weightKg":20,"restSec":60}]},
          {"name":"Curl","supersetGroup":"B","restSecDefault":60,"sets":[{"reps":12,"weightKg":40,"setType":"warmup"}]}]}}
        """)
        XCTAssertEqual(detail.durationSec, 3480)
        let blocks = DoneWorkout.blocks(DoneWorkout.exercises(of: detail))
        XCTAssertEqual(blocks.count, 1)
        XCTAssertTrue(blocks[0].isGroup)
        XCTAssertEqual(blocks[0].roundRestSec, 60)
        XCTAssertEqual(blocks[0].members[1].exercise.sets.first?.type, .warmup)
    }
}

final class JournalColumnsTests: XCTestCase {
    @MainActor
    private func model(_ store: InMemoryDeviceProfileStore) -> JournalModel {
        JournalModel(context: FadioContext(reader: CachingReader(sender: StubSender(), cache: MemoryResponseCache()),
                                           writer: RecordingWriter(), now: { noon }, timeZone: { paris }), store: store)
    }

    @MainActor
    func testOrderIsKeptBetweenVisits() async {
        let store = InMemoryDeviceProfileStore()
        let first = model(store)
        first.moveColumns(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(first.columns, [.workout, .kcal, .steps, .weight])
        first.moveColumns(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(first.columns, [.kcal, .workout, .steps, .weight])
        first.toggle(.balance)
        let second = model(store)
        XCTAssertEqual(second.columns, [.kcal, .workout, .steps, .weight, .balance])
        XCTAssertFalse(second.hiddenColumns.contains(.balance))
        second.resetColumns()
        XCTAssertEqual(model(store).columns, JournalColumn.defaults)
    }

    @MainActor
    func testUnreadableChoiceFallsBack() async {
        let store = InMemoryDeviceProfileStore()
        store.set(Data(#"["nimporte","steps","steps"]"#.utf8), for: "journalColumns")
        XCTAssertEqual(model(store).columns, [.steps])
        store.set(Data(#"["nimporte"]"#.utf8), for: "journalColumns")
        XCTAssertEqual(model(store).columns, JournalColumn.defaults)
    }

    func testBalanceNeedsMeals() throws {
        let entries = try decode([DayEntry].self, """
        [{"date":"2026-12-15","kcalIn":2000,"kcalOut":2300,"p":120},{"date":"2026-12-16","kcalOut":2300,"steps":4000,"balance":-2300}]
        """)
        let rows = JournalBuilder.rows(entries: entries, sessionsByDay: [:])
        XCTAssertEqual(rows.map(\.balance), [nil, -300], "sans repas noté, pas de faux déficit")
        XCTAssertEqual(rows[1].protein, 120)
        XCTAssertEqual(JournalCSV.make([rows[1]], columns: [.burned, .balance]), "date,burned,balance\n2026-12-15,2300,-300\n")
    }
}

final class AchievementGroupTests: XCTestCase {
    func testObjectiveNameWithoutPrefix() {
        XCTAssertEqual(ObjectiveTitle.name("Objectif accompli: Faire 3 séances"), "Faire 3 séances")
        XCTAssertEqual(ObjectiveTitle.name("Objectif accompli : 10 000 pas"), "10 000 pas")
        XCTAssertEqual(ObjectiveTitle.name("Boire 2 L"), "Boire 2 L")
    }

    func testRepeatedObjectivesAreCounted() throws {
        let unlocks = try decode(LooseList<BadgeUnlock>.self, """
        {"unlocks":[{"kind":"objective","id":"1","title":"Objectif accompli: 3 séances"},
                    {"kind":"level_up","id":"2","level":7},{"kind":"level_up","id":"3","level":6},
                    {"kind":"objective","id":"4","title":"Objectif accompli: 3 séances"},
                    {"kind":"badge","id":"5","badge":{"key":"k","name":"25 séances"}}]}
        """).items
        let groups = UnlockGroup.grouping(unlocks)
        XCTAssertEqual(groups.map(\.id), ["1", "2", "3", "5"])
        XCTAssertEqual(groups.map(\.count), [2, 1, 1, 1])
    }
}

final class LeaderboardMetricTests: XCTestCase {
    @MainActor
    func testPeriodMetricsFromDemo() async {
        let sender = DemoServer.querySender(now: noon, timeZone: paris)
        let context = FadioContext(reader: CachingReader(sender: sender, cache: MemoryResponseCache(), now: { noon }),
                                   writer: RecordingWriter(), now: { noon }, timeZone: { paris })
        let model = SocialLeaderboardModel(context: context, currentUserID: DemoData.userID)
        model.metric = .sessions
        await model.load()
        XCTAssertFalse(model.isUnavailable)
        XCTAssertEqual(model.rows.first?.row.user?.id, "u-hugo")
        XCTAssertEqual(model.rows.first?.score, 5)
        model.period = .month
        await model.load()
        XCTAssertEqual(model.rows.first?.score, 17)
    }

    /// Le serveur d'aujourd'hui répond toujours l'XP : on ne la fait pas passer pour des pas.
    @MainActor
    func testOldServerSaysSoon() async {
        let sender = StubSender()
        sender.respond("GET /gamification/leaderboard", json: #"{"entries":[{"rank":1,"userId":"u1","xp":900}]}"#)
        let model = SocialLeaderboardModel(context: FadioContext.stub(sender, now: { noon }, timeZone: paris), currentUserID: nil)
        await model.load()
        XCTAssertEqual(model.rows.count, 1)
        model.metric = .steps
        await model.load()
        XCTAssertTrue(model.isUnavailable)
        XCTAssertTrue(model.rows.isEmpty)
    }
}
