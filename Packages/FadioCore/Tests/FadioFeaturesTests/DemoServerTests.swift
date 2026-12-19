import XCTest
@testable import FadioFeatures

/// Le serveur de démo doit remplir chaque écran principal sans aucune erreur de lecture.
private let paris = TimeZone(identifier: "Europe/Paris")!
/// Jeudi 17 décembre 2026, 11 h à Paris.
private let thursday = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
/// Lundi 14 décembre 2026, 8 h à Paris.
private let monday = ISO8601DateFormatter().date(from: "2026-12-14T07:00:00Z")!

@MainActor
final class DemoServerTests: XCTestCase {

    /// Transmet au serveur de démo et retient chaque lecture qui échoue.
    private final class Checking: APISending, @unchecked Sendable {
        let inner: any APISending
        private let lock = NSLock()
        private var failed: [String] = []
        private var seen: [String] = []
        init(_ inner: any APISending) { self.inner = inner }

        var failures: [String] { lock.withLock { failed } }
        var requests: [String] { lock.withLock { seen } }

        func send(_ request: APIRequest) async throws -> HTTPResponse {
            let key = "\(request.method.rawValue) \(request.path)"
            lock.withLock { seen.append(key) }
            do {
                return try await inner.send(request)
            } catch {
                lock.withLock { failed.append("\(key) \(request.query)") }
                throw error
            }
        }
    }

    private func context(_ now: Date, _ sender: Checking) -> FadioContext {
        FadioContext(reader: CachingReader(sender: sender, cache: MemoryResponseCache(), now: { now }),
                     writer: RecordingWriter(), now: { now }, timeZone: { paris })
    }

    private func loadEverything(_ ctx: FadioContext) async -> [String: Any] {
        var models: [String: Any] = [:]
        let today = TodayModel(context: ctx, memory: TodayMemory(store: InMemoryTodayStore()))
        FileHandle.standardError.write(Data("[diag] chargement : today\n".utf8))
        await today.load(); models["today"] = today
        let week = WeekModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : week\n".utf8))
        await week.load(); models["week"] = week
        let you = YouHomeModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : you\n".utf8))
        await you.load(); models["you"] = you
        let feed = FeedModel(context: ctx, currentUserID: DemoData.userID)
        FileHandle.standardError.write(Data("[diag] chargement : feed\n".utf8))
        await feed.load(); models["feed"] = feed
        let notifications = NotificationsModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : notifications\n".utf8))
        await notifications.load(); models["notifications"] = notifications
        let badges = BadgesModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : badges\n".utf8))
        await badges.load(); models["badges"] = badges
        let leaderboard = LeaderboardModel(context: ctx, currentUserID: DemoData.userID)
        FileHandle.standardError.write(Data("[diag] chargement : leaderboard\n".utf8))
        await leaderboard.load(); models["leaderboard"] = leaderboard
        let objectives = ObjectivesModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : objectives\n".utf8))
        await objectives.load(); models["objectives"] = objectives
        let friends = FriendsModel(context: ctx, currentUserID: DemoData.userID)
        FileHandle.standardError.write(Data("[diag] chargement : friends\n".utf8))
        await friends.load(); models["friends"] = friends
        let weight = WeightHistoryModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : weight\n".utf8))
        await weight.load(); models["weight"] = weight
        let programs = ProgramsModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : programs\n".utf8))
        await programs.load(); models["programs"] = programs
        let history = WorkoutHistoryModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : history\n".utf8))
        await history.load(); models["history"] = history
        let catalog = ExerciseCatalogModel(context: ctx, persistence: MemoryExerciseCatalogPersistence())
        FileHandle.standardError.write(Data("[diag] chargement : catalog\n".utf8))
        await catalog.refresh(); models["catalog"] = catalog
        let mealLog = MealLogModel(context: ctx, day: ctx.today, slotKey: nil, query: nil)
        FileHandle.standardError.write(Data("[diag] chargement : mealLog\n".utf8))
        await mealLog.load(); models["mealLog"] = mealLog
        let recipes = RecipesModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : recipes\n".utf8))
        await recipes.load(); models["recipes"] = recipes
        let myFoods = MyFoodsModel(context: ctx)
        FileHandle.standardError.write(Data("[diag] chargement : myFoods\n".utf8))
        await myFoods.load(); models["myFoods"] = myFoods
        FileHandle.standardError.write(Data("[diag] chargement : HydrationGoalModel\n".utf8))
        await HydrationGoalModel(context: ctx).load()
        FileHandle.standardError.write(Data("[diag] chargement : DataQualityModel\n".utf8))
        await DataQualityModel(context: ctx).load()
        FileHandle.standardError.write(Data("[diag] chargement : InsightsModel\n".utf8))
        await InsightsModel(context: ctx, memory: TodayMemory(store: InMemoryTodayStore()), periodStart: nil).load()
        let preferences = PreferencesModel(profile: DemoServer.profile())
        FileHandle.standardError.write(Data("[diag] chargement : preferences\n".utf8))
        await preferences.load(using: ctx.reader); models["preferences"] = preferences
        let plan = GoalPlanEditorModel(profile: DemoServer.profile(), today: ctx.today)
        FileHandle.standardError.write(Data("[diag] chargement : plan\n".utf8))
        await plan.load(using: ctx.reader)
        FileHandle.standardError.write(Data("[diag] chargement : plan\n".utf8))
        await plan.loadHistory(using: ctx.reader); models["plan"] = plan
        let integrations = IntegrationsModel()
        FileHandle.standardError.write(Data("[diag] chargement : integrations\n".utf8))
        await integrations.load(using: ctx.reader); models["integrations"] = integrations
        let key = OpenAIKeyModel()
        FileHandle.standardError.write(Data("[diag] chargement : key\n".utf8))
        await key.load(using: ctx.reader); models["key"] = key
        return models
    }

    // MARK: Contexte complet (query lue)

    func testThursdayEveryScreenLoadsWithoutAnyFailedRead() async throws {
        let sender = Checking(DemoServer.querySender(now: thursday, timeZone: paris))
        let ctx = context(thursday, sender)
        let models = await loadEverything(ctx)
        XCTAssertEqual(sender.failures, [], "lectures en échec : \(sender.failures)")
        XCTAssertGreaterThan(sender.requests.count, 30)

        let today = try XCTUnwrap(models["today"] as? TodayModel)
        XCTAssertNil(today.summary.error)
        XCTAssertEqual(today.ring?.goal, 2_100)
        XCTAssertEqual(today.summary.value?.status?.kcalIn?.remaining, 990)
        XCTAssertEqual(today.waterLiters, 1.2, accuracy: 0.001)
        XCTAssertEqual(today.plannedSession?.name, "Push")
        XCTAssertNil(today.inProgressSession)
        XCTAssertEqual(today.meals.value?.count, 2)
        XCTAssertEqual(today.meals.value?.map(\.totals.kcal).reduce(0) { $0 + ($1 ?? 0) }, 1_110)
        XCTAssertEqual(today.mealSlotKeys, ["breakfast", "lunch", "snack", "dinner"])
        XCTAssertEqual(today.openIssues.count, 1)
        XCTAssertNotNil(today.latestWeeklyInsight)
        XCTAssertNotNil(today.now)
        // Le fil du jour : seulement la séance d'aujourd'hui.
        let workouts = today.feed.filter { if case .workout = $0 { return true } else { return false } }
        XCTAssertEqual(workouts.count, 1)
        XCTAssertTrue(today.feed.contains(.emptySlot(slotKey: "dinner")))

        let week = try XCTUnwrap(models["week"] as? WeekModel)
        let days = try XCTUnwrap(week.days.value)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.day.rawValue, "2026-12-14")
        XCTAssertEqual(WeekBuilder.workoutCounts(days).done, 3)
        XCTAssertEqual(days.first { $0.isToday }?.planned.map(\.name), ["Push"])
        XCTAssertTrue(days.filter { !$0.isFuture }.allSatisfy { $0.kcalIn != nil })
        if case .available(let insight) = week.insight {
            XCTAssertEqual(insight.periodStart, "2026-12-07")
        } else {
            XCTFail("bilan attendu : \(week.insight)")
        }
        XCTAssertEqual(week.monthFocus, "Dormir 7 h par nuit")
        XCTAssertEqual(week.monthGoals.count, 2)
        XCTAssertEqual(week.routines.count, 1)

        let you = try XCTUnwrap(models["you"] as? YouHomeModel)
        XCTAssertNil(you.firstError)
        XCTAssertEqual(you.profile.value?.displayName, "Camille")
        XCTAssertNotNil(you.gamification.value)
        XCTAssertEqual(you.unlocks.value?.count, 1)
        XCTAssertEqual(you.objectives.value?.count, 2)
        XCTAssertEqual(you.friends.value?.count, 3)
        let points = try XCTUnwrap(you.weight.value)
        XCTAssertGreaterThan(points.count, 20)
        let weeks = try XCTUnwrap(you.weeklyWorkouts.value)
        XCTAssertGreaterThan(weeks.count, 4)
        XCTAssertEqual(you.unreadNotifications, 2)

        let feed = try XCTUnwrap(models["feed"] as? FeedModel)
        XCTAssertEqual(feed.state.value?.count, 3)
        let notifications = try XCTUnwrap(models["notifications"] as? NotificationsModel)
        XCTAssertEqual(notifications.state.value?.count, 3)
        let badges = try XCTUnwrap(models["badges"] as? BadgesModel)
        XCTAssertGreaterThanOrEqual(badges.state.value?.count ?? 0, 6)
        let leaderboard = try XCTUnwrap(models["leaderboard"] as? LeaderboardModel)
        XCTAssertEqual(leaderboard.state.value?.count, 4)
        let objectives = try XCTUnwrap(models["objectives"] as? ObjectivesModel)
        XCTAssertEqual(objectives.state.value?.count, 2)
        let friends = try XCTUnwrap(models["friends"] as? FriendsModel)
        XCTAssertEqual(friends.state.value?.friends.count, 3)
        XCTAssertEqual(friends.state.value?.received.count, 1)
        let weight = try XCTUnwrap(models["weight"] as? WeightHistoryModel)
        XCTAssertGreaterThan(weight.state.value?.count ?? 0, 20)

        let programs = try XCTUnwrap(models["programs"] as? ProgramsModel)
        XCTAssertEqual(programs.routines.value?.first?.days?.count, 3)
        let history = try XCTUnwrap(models["history"] as? WorkoutHistoryModel)
        XCTAssertNil(history.state.error)
        XCTAssertEqual(history.sessions.count, 20)
        XCTAssertTrue(history.sessions.allSatisfy { $0.status == "completed" })
        let catalog = try XCTUnwrap(models["catalog"] as? ExerciseCatalogModel)
        XCTAssertNil(catalog.error)
        XCTAssertEqual(catalog.all.count, 10)

        let mealLog = try XCTUnwrap(models["mealLog"] as? MealLogModel)
        XCTAssertEqual(mealLog.slots.map(\.key), ["breakfast", "lunch", "snack", "dinner"])
        XCTAssertGreaterThan(mealLog.recent.value?.count ?? 0, 3)
        XCTAssertGreaterThan(mealLog.frequent.value?.count ?? 0, 3)
        XCTAssertEqual(mealLog.recipes.value?.count, 2)
        XCTAssertEqual(mealLog.dayMeals.count, 2)
        let recipes = try XCTUnwrap(models["recipes"] as? RecipesModel)
        XCTAssertEqual(recipes.recipes.value?.count, 2)
        let myFoods = try XCTUnwrap(models["myFoods"] as? MyFoodsModel)
        XCTAssertNil(myFoods.foods.error)

        let preferences = try XCTUnwrap(models["preferences"] as? PreferencesModel)
        XCTAssertEqual(preferences.hydrationLiters, 2.5)
        let plan = try XCTUnwrap(models["plan"] as? GoalPlanEditorModel)
        XCTAssertNotNil(plan.settings.value)
        XCTAssertNotNil(plan.history.value)
        let integrations = try XCTUnwrap(models["integrations"] as? IntegrationsModel)
        XCTAssertNotNil(integrations.status.value)
        XCTAssertEqual(integrations.connections.value?.count, 1)
    }

    func testMondayWeekHasOnlyTodayAndLastWeekStillHasItsWorkouts() async throws {
        let sender = Checking(DemoServer.querySender(now: monday, timeZone: paris))
        let ctx = context(monday, sender)
        let models = await loadEverything(ctx)
        XCTAssertEqual(sender.failures, [], "lectures en échec : \(sender.failures)")

        let today = try XCTUnwrap(models["today"] as? TodayModel)
        XCTAssertEqual(today.day.rawValue, "2026-12-14")
        XCTAssertEqual(today.plannedSession?.name, "Push")
        let week = try XCTUnwrap(models["week"] as? WeekModel)
        let days = try XCTUnwrap(week.days.value)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(WeekBuilder.workoutCounts(days).done, 0)
        XCTAssertEqual(WeekBuilder.workoutCounts(days).planned, 1)
        if case .available(let insight) = week.insight {
            XCTAssertEqual(insight.periodStart, "2026-12-07")
        } else {
            XCTFail("bilan attendu : \(week.insight)")
        }
        // La semaine précédente garde ses 3 séances.
        await week.previousWeek()
        XCTAssertEqual(WeekBuilder.workoutCounts(try XCTUnwrap(week.days.value)).done, 3)
        XCTAssertEqual(sender.failures, [])
    }

    // MARK: StubSender (réponse par chemin)

    func testStubSenderCoversEveryReadAndKeepsTodaysFeedRight() async throws {
        let stub = DemoServer.sender(now: thursday, timeZone: paris)
        let sender = Checking(stub)
        let ctx = context(thursday, sender)
        let models = await loadEverything(ctx)
        XCTAssertEqual(sender.failures, [], "lectures en échec : \(sender.failures)")
        let today = try XCTUnwrap(models["today"] as? TodayModel)
        XCTAssertEqual(today.plannedSession?.name, "Push")
        let workouts = today.feed.filter { if case .workout = $0 { return true } else { return false } }
        XCTAssertEqual(workouts.count, 1)
        // `FadioContext.stub` accepte ce serveur tel quel.
        let stubbed = FadioContext.stub(DemoServer.sender(now: thursday, timeZone: paris), now: { thursday }, timeZone: paris)
        let model = TodayModel(context: stubbed, memory: TodayMemory(store: InMemoryTodayStore()))
        await model.load()
        XCTAssertNil(model.summary.error)
    }

    func testDemoContextIsTheQueryAwareOne() async throws {
        let ctx = DemoServer.context(now: thursday, timeZone: paris)
        XCTAssertEqual(ctx.today.rawValue, "2026-12-17")
        let week = WeekModel(context: ctx)
        await week.load()
        XCTAssertEqual(WeekBuilder.workoutCounts(try XCTUnwrap(week.days.value)).done, 3)
    }

    func testCommentsOfTheFeedPostsLoad() async throws {
        let sender = Checking(DemoServer.querySender(now: thursday, timeZone: paris))
        let ctx = context(thursday, sender)
        for (post, count) in [("p1", 3), ("p2", 1), ("p3", 0)] {
            let model = CommentsModel(postID: post, context: ctx, currentUser: nil)
            await model.load()
            XCTAssertEqual(model.items.count, count, post)
        }
        XCTAssertEqual(sender.failures, [])
    }

    // MARK: Profil et secrets

    func testProfileIsCamilleInParis() async {
        let profile = DemoServer.profile()
        XCTAssertEqual(profile.displayName, "Camille")
        XCTAssertEqual(profile.timeZone.identifier, "Europe/Paris")
        XCTAssertEqual(profile.goalTypeValue, .lose)
        XCTAssertEqual(profile.currentWeightKg, 66.8)
        XCTAssertEqual(profile.onboardingCompleted, true)
    }

    func testNoRealSecretIsServed() async throws {
        let stub = DemoServer.sender(now: thursday, timeZone: paris)
        let response = try await stub.send(.get("/users/me/private"))
        let text = String(decoding: response.body, as: UTF8.self)
        XCTAssertFalse(text.contains("sk-"), "jamais une vraie clé OpenAI")
        let data: PrivateData = try JSONCoding.decoder.decode(PrivateData.self, from: response.body)
        XCTAssertTrue(data.hasOpenAIKey)
    }

    func testWeightTrendGoesSlightlyDown() async throws {
        let stub = DemoServer.sender(now: thursday, timeZone: paris)
        let response = try await stub.send(.get("/entries"))
        let entries = try JSONCoding.decoder.decode(LenientList<DayEntry>.self, from: response.body).items
        let weights = entries.compactMap { e in e.weight.map { (e.day!, $0) } }.sorted { $0.0 < $1.0 }
        let first = try XCTUnwrap(weights.first?.1), last = try XCTUnwrap(weights.last?.1)
        XCTAssertGreaterThan(first - last, 1.0)
        XCTAssertLessThan(first - last, 3.0)
        XCTAssertEqual(weights.last?.0.rawValue, "2026-12-17")
    }
}
