import XCTest
@testable import FadioFeatures

final class SurfacesDeepLinkTests: XCTestCase {
    private func link(_ string: String) -> DeepLink? { DeepLink(url: URL(string: string)!) }
    private let today = DayKey("2026-12-17")!

    func testParsesTabs() {
        XCTAssertEqual(link("fadiotest://today"), .today)
        XCTAssertEqual(link("fadiotest://"), .today)
        XCTAssertEqual(link("fadiotest://training"), .training)
        XCTAssertEqual(link("fadiotest://week"), .training, "ancien lien de l'onglet Semaine")
        XCTAssertEqual(link("fadiotest://nutrition"), .nutrition)
        XCTAssertEqual(link("fadiotest://social"), .social)
        XCTAssertEqual(link("FADIOTEST://You"), .profile, "ancien lien de l'onglet Toi")
        XCTAssertEqual(link("fadiotest://profile"), .profile)
        XCTAssertEqual(link("fadiotest://settings"), .settings)
    }

    func testParsesLogs() {
        XCTAssertEqual(link("fadiotest://log/water?ml=250"), .water(milliliters: 250))
        XCTAssertEqual(link("fadiotest://log/water"), .water(milliliters: nil))
        XCTAssertEqual(link("fadiotest://log/water?ml=abc"), .water(milliliters: nil))
        XCTAssertEqual(link("fadiotest://log/water?ml=999999"), .water(milliliters: nil), "quantité absurde ignorée")
        XCTAssertEqual(link("fadiotest://log/weight"), .weight)
        XCTAssertEqual(link("fadiotest://log/recovery"), .recovery)
        XCTAssertNil(link("fadiotest://log"))
        XCTAssertNil(link("fadiotest://log/beer"))
    }

    func testParsesMealCameraWorkoutDraft() {
        XCTAssertEqual(link("fadiotest://meal?slot=Lunch&q=riz%20poulet"), .meal(slotKey: "lunch", query: "riz poulet"))
        XCTAssertEqual(link("fadiotest://meal"), .meal(slotKey: nil, query: nil))
        XCTAssertEqual(link("fadiotest://camera"), .camera(.auto))
        XCTAssertEqual(link("fadiotest://camera/barcode"), .camera(.barcode))
        XCTAssertEqual(link("fadiotest://camera?mode=plate"), .camera(.plate))
        XCTAssertEqual(link("fadiotest://camera/unknown"), .camera(.auto))
        XCTAssertEqual(link("fadiotest://workout/start"), .startWorkout)
        XCTAssertEqual(link("fadiotest://workout"), .startWorkout)
        XCTAssertEqual(link("fadiotest://workout/resume"), .resumeWorkout)
        XCTAssertEqual(link("fadiotest://workout/programs"), .programs)
        XCTAssertNil(link("fadiotest://workout/delete"))
        XCTAssertEqual(link("fadiotest://draft/AbC-12"), .draft(id: "AbC-12"), "l'identifiant garde sa casse")
        XCTAssertNil(link("fadiotest://draft"))
    }

    func testRejectsOtherSchemesAndUnknownPaths() {
        XCTAssertNil(link("fadio://today"))
        XCTAssertNil(link("https://fittrack.pixelprestige.fr/today"))
        XCTAssertNil(link("fadiotest://nowhere"))
        XCTAssertNil(link("fadiotest://today/extra"))
    }

    func testURLRoundTrip() {
        let links: [DeepLink] = [.today, .training, .nutrition, .social, .profile, .water(milliliters: 250), .water(milliliters: nil), .weight, .recovery,
                                 .meal(slotKey: "dinner", query: "pâtes"), .meal(slotKey: nil, query: nil),
                                 .camera(.auto), .camera(.barcode), .startWorkout, .resumeWorkout, .programs, .history,
                                 .draft(id: "d-42"), .dataQuality, .insight, .notifications, .friends, .settings]
        for original in links {
            XCTAssertEqual(DeepLink(url: original.url), original, original.url.absoluteString)
        }
    }

    func testScreenLinksRoundTripAndOpenTheirSheet() {
        for screen in AppScreen.allCases {
            let original = DeepLink.screen(screen)
            XCTAssertEqual(DeepLink(url: original.url), original, original.url.absoluteString)
        }
        XCTAssertEqual(link("fadiotest://screen/energy")?.command(today: today), .present(.today(.energy(day: today)), on: .today))
        XCTAssertEqual(link("fadiotest://screen/leaderboard")?.command(today: today), .present(.social(.leaderboard), on: .social))
        XCTAssertEqual(link("fadiotest://screen/shopping-list")?.command(today: today), .present(.nutrition(.shoppingList), on: .nutrition))
        XCTAssertEqual(link("fadiotest://screen/connections")?.command(today: today), .present(.you(.connections), on: .today))
        XCTAssertEqual(link("fadiotest://screen/integrations")?.command(today: today), .present(.settings(.integrations), on: .today))
        XCTAssertNil(link("fadiotest://screen/unknown"))
        XCTAssertNil(link("fadiotest://screen"))
    }

    func testCommandsUseTheUsersDay() {
        XCTAssertEqual(DeepLink.water(milliliters: 250).command(today: today), .present(.today(.water(day: today)), on: .today))
        XCTAssertEqual(DeepLink.meal(slotKey: "lunch", query: nil).command(today: today),
                       .present(.nutrition(.logMeal(day: today, slotKey: "lunch", query: nil)), on: .today))
        XCTAssertEqual(DeepLink.camera(.barcode).command(today: today),
                       .presentFull(.nutrition(.camera(day: today, slotKey: nil, mode: .barcode)), on: .today))
        XCTAssertEqual(DeepLink.training.command(today: today), .show(.training))
        XCTAssertEqual(DeepLink.profile.command(today: today), .showProfile)
        XCTAssertEqual(DeepLink.startWorkout.command(today: today), .startWorkout)
        XCTAssertEqual(DeepLink.settings.command(today: today), .present(.settings(.settings), on: .today))
        XCTAssertEqual(DeepLink.friends.command(today: today), .present(.you(.friends), on: .social))
    }

    @MainActor
    func testRouterAppliesCommands() async {
        let router = AppRouter()
        router.startWorkout(.empty(name: nil))
        XCTAssertTrue(router.apply(.present(.today(.water(day: today)), on: .today)))
        XCTAssertEqual(router.sheet, .today(.water(day: today)))
        XCTAssertTrue(router.isLiveWorkoutMinimized, "la séance passe en capsule, elle n'est pas perdue")
        XCTAssertNotNil(router.liveWorkout)

        XCTAssertTrue(router.apply(.showProfile))
        XCTAssertEqual(router.tab, .today)
        XCTAssertTrue(router.isProfileShown)

        XCTAssertTrue(router.apply(.show(.training)))
        XCTAssertEqual(router.tab, .training)
        XCTAssertFalse(router.isProfileShown, "changer d'onglet referme le profil")
        XCTAssertNil(router.sheet)

        XCTAssertTrue(router.apply(.presentFull(.nutrition(.camera(day: today, slotKey: nil, mode: .auto)), on: .today)))
        XCTAssertEqual(router.tab, .today)
        XCTAssertNotNil(router.fullScreen)
        XCTAssertFalse(router.apply(.startWorkout))
    }
}

final class SurfacesQuickActionTests: XCTestCase {
    func testTypesRoundTrip() {
        for action in QuickAction.allCases {
            XCTAssertEqual(QuickAction(type: action.type), action)
        }
        XCTAssertNil(QuickAction(type: "fr.pixelprestige.fadio.test.quick.unknown"))
        XCTAssertNil(QuickAction(type: "water"))
    }

    func testLinksAndTitles() {
        XCTAssertEqual(QuickAction.water.link, .water(milliliters: nil))
        XCTAssertEqual(QuickAction.workout.link, .startWorkout)
        XCTAssertEqual(QuickAction.camera.link, .camera(.auto))
        XCTAssertEqual(QuickAction.workout.titleKey(hasLiveWorkout: true), "surfaces.quick.workout.resume")
        XCTAssertEqual(QuickAction.workout.titleKey(hasLiveWorkout: false), "surfaces.quick.workout.start")
        XCTAssertEqual(QuickAction.ordered(hasLiveWorkout: true).first, .workout)
        XCTAssertEqual(QuickAction.ordered(hasLiveWorkout: false).count, 4)
    }
}

final class SurfacesSnapshotTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!
    private let summaryJSON = #"{"date":"2026-12-16","hasEntry":true,"entry":{"date":"2026-12-16","kcalIn":1850,"steps":9400,"water":1.75,"weight":81.4,"p":142},"energy":{"kcalIn":1850,"kcalOut":2620},"goals":{"kcalIn":2380,"macros":{"proteinGoal":165},"steps":9000,"hydration":2.5},"status":{"kcalIn":{"status":"under","remaining":530},"hydration":{"status":"under","remaining":0.75}}}"#

    private func summary(_ json: String? = nil) throws -> DaySummary {
        try JSONCoding.decoder.decode(DaySummary.self, from: Data((json ?? summaryJSON).utf8))
    }

    func testBuildsFromSummaryWithoutRecomputing() throws {
        let now = Date(timeIntervalSince1970: 1_797_440_000)
        let snapshot = WidgetSnapshot(summary: try summary(), fallbackDay: DayKey("2026-12-01")!, timeZone: paris,
                                      now: now, hour: 16)
        XCTAssertEqual(snapshot.day, DayKey("2026-12-16"))
        XCTAssertEqual(snapshot.kcalIn, 1850)
        XCTAssertEqual(snapshot.kcalGoal, 2380)
        XCTAssertEqual(snapshot.kcalRemaining, 530, "le reste vient de l'API (2380 − 1850 = 530 n'est pas recalculé)")
        XCTAssertEqual(snapshot.waterLiters, 1.75)
        XCTAssertEqual(snapshot.waterGoalLiters, 2.5)
        XCTAssertEqual(snapshot.waterRemainingLiters, 0.75)
        XCTAssertEqual(snapshot.steps, 9400)
        XCTAssertEqual(snapshot.stepsGoal, 9000)
        XCTAssertEqual(snapshot.proteinGrams, 142)
        XCTAssertEqual(snapshot.proteinGoalGrams, 165)
        XCTAssertEqual(snapshot.weightKg, 81.4)
        XCTAssertEqual(snapshot.timeZoneID, "Europe/Paris")
        XCTAssertEqual(snapshot.nextAction, .drinkWater)
    }

    func testRemainingIsNilWhenTheAPIDoesNotGiveIt() throws {
        let snapshot = WidgetSnapshot(summary: try summary(#"{"date":"2026-12-16","goals":{"kcalIn":2000},"energy":{"kcalIn":500}}"#),
                                      fallbackDay: DayKey("2026-12-16")!, timeZone: paris, now: Date(), hour: 16)
        XCTAssertNil(snapshot.kcalRemaining)
        XCTAssertEqual(snapshot.kcalIn, 500)
    }

    func testNextActionRules() {
        typealias S = WidgetSnapshot
        XCTAssertEqual(S.nextAction(liveWorkout: true, weighedIn: false, waterRemaining: 1, hydrationStatus: nil, kcalStatus: nil, hour: 8), .resumeWorkout)
        XCTAssertEqual(S.nextAction(liveWorkout: false, weighedIn: false, waterRemaining: 1, hydrationStatus: nil, kcalStatus: nil, hour: 7), .weighIn)
        XCTAssertEqual(S.nextAction(liveWorkout: false, weighedIn: true, waterRemaining: 1, hydrationStatus: nil, kcalStatus: "under", hour: 12), .logMeal)
        XCTAssertEqual(S.nextAction(liveWorkout: false, weighedIn: true, waterRemaining: 1, hydrationStatus: "under", kcalStatus: "under", hour: 16), .drinkWater)
        XCTAssertEqual(S.nextAction(liveWorkout: false, weighedIn: true, waterRemaining: 0, hydrationStatus: "on_target", kcalStatus: "on_target", hour: 16), .allSet)
        XCTAssertEqual(S.nextAction(liveWorkout: false, weighedIn: true, waterRemaining: nil, hydrationStatus: nil, kcalStatus: "under", hour: 23), .allSet)
        XCTAssertEqual(S.NextAction.weighIn.link, .weight)
    }

    func testStalenessUsesTheProfileTimeZone() {
        let snapshot = WidgetSnapshot(day: DayKey("2026-12-16")!, timeZoneID: "Europe/Paris", generatedAt: Date())
        // 2026-12-16 23:30 UTC = 17 décembre 00:30 à Paris : l'instantané du 16 est périmé.
        let lateUTC = ISO8601DateFormatter().date(from: "2026-12-16T23:30:00Z")!
        XCTAssertFalse(snapshot.isCurrent(at: lateUTC))
        let afternoon = ISO8601DateFormatter().date(from: "2026-12-16T15:00:00Z")!
        XCTAssertTrue(snapshot.isCurrent(at: afternoon))
    }

    func testStoreRoundTripAndClear() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        XCTAssertNil(store.load())
        var snapshot = WidgetSnapshot(day: DayKey("2026-12-16")!, timeZoneID: "Europe/Paris",
                                      generatedAt: Date(timeIntervalSince1970: 1_797_440_000), nextAction: .logMeal)
        snapshot.kcalRemaining = 530
        snapshot.liveWorkoutName = "Push A"
        try store.save(snapshot)
        XCTAssertEqual(store.load(), snapshot)
        store.clear()
        XCTAssertNil(store.load())
    }

    func testStoreIgnoresOtherVersions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":99,"day":"2026-12-16","timeZoneID":"Europe/Paris","generatedAt":"2026-12-16T10:00:00Z","nextAction":"allSet"}"#
        try Data(json.utf8).write(to: directory.appendingPathComponent(WidgetSnapshotStore.fileName))
        XCTAssertNil(WidgetSnapshotStore(directory: directory).load())
    }

    func testFraction() {
        XCTAssertEqual(WidgetSnapshot.fraction(1850, of: 2380)!, 1850.0 / 2380.0, accuracy: 0.0001)
        XCTAssertEqual(WidgetSnapshot.fraction(3000, of: 2000), 1)
        XCTAssertEqual(WidgetSnapshot.fraction(nil, of: 2000), 0)
        XCTAssertNil(WidgetSnapshot.fraction(100, of: nil))
        XCTAssertNil(WidgetSnapshot.fraction(100, of: 0))
    }

    func testRemainingToday() throws {
        let remaining = RemainingToday(summary: try summary())
        XCTAssertEqual(remaining, RemainingToday(kcal: 530, waterLiters: 0.75, steps: 0), "9 400 pas pour 9 000 : il n'en reste pas")
        XCTAssertFalse(remaining.isEmpty)
    }
}

final class SurfacesWorkoutLauncherTests: XCTestCase {
    private let path = "/workouts/sessions"

    func testResumesTheSessionInProgress() async {
        let api = FakeAPI()
        api.on(.get, path, .success(#"{"sessions":[{"id":"s-live","status":"in_progress","name":"Push"}]}"#))
        let choice = await WorkoutLauncher.choose(context: makeContext(api: api))
        XCTAssertEqual(choice, .start(.resume(sessionId: "s-live")))
        XCTAssertEqual(api.requests.first?.query["status"], "in_progress")
    }

    func testStartsTodaysPlannedSessionOtherwise() async {
        let api = FakeAPI()
        api.on(.get, path, .success(#"{"sessions":[]}"#))
        api.on(.get, path, .success(#"{"sessions":[{"id":"s-plan","status":"planned","entryDate":"2026-12-17"}]}"#))
        let context = makeContext(api: api, now: ISO8601DateFormatter().date(from: "2026-12-17T08:00:00Z")!)
        let choice = await WorkoutLauncher.choose(context: context)
        XCTAssertEqual(choice, .start(.planned(sessionId: "s-plan")))
        XCTAssertEqual(api.requests.last?.query["date"], "2026-12-17")
    }

    func testIgnoresSessionsWithAnotherStatus() async {
        let api = FakeAPI()
        // Un serveur qui ignorerait le filtre : la séance terminée ne doit pas être « reprise ».
        api.on(.get, path, .success(#"{"sessions":[{"id":"done","status":"completed"}]}"#))
        let choice = await WorkoutLauncher.choose(context: makeContext(api: api))
        XCTAssertEqual(choice, .start(.empty(name: nil)))
    }

    func testOfflineStartsAnEmptySessionOrNothingToResume() async {
        let api = FakeAPI()
        api.on(.get, path, .failure(APIError(kind: .transport)))
        let start = await WorkoutLauncher.choose(context: makeContext(api: api))
        XCTAssertEqual(start, .start(.empty(name: nil)))
        let resume = await WorkoutLauncher.choose(context: makeContext(api: api), resumeOnly: true)
        XCTAssertEqual(resume, .nothingToResume)
    }

    func testStartWorkoutFromAURLNeverCreatesASession() throws {
        let today = DayKey("2026-12-17")!
        let link = try XCTUnwrap(DeepLink(url: URL(string: "fadiotest://workout/start")!))
        XCTAssertEqual(link.command(today: today, fromURL: true), .resumeOrPrograms)
        XCTAssertEqual(link.command(today: today), .startWorkout, "action rapide, intent : démarrage permis")
        XCTAssertEqual(SurfaceCommand.programsFallback, .present(.workout(.programs), on: .training))
    }

    @MainActor
    func testRouterLeavesWorkoutCommandsToTheApp() async {
        let router = AppRouter()
        XCTAssertFalse(router.apply(.resumeOrPrograms))
        XCTAssertNil(router.sheet)
    }

    func testPendingWaterBumpsOnlyTodaysWaterAndStaleReadsKeepIt() {
        let paris = TimeZone(identifier: "Europe/Paris")!
        let now = Date(timeIntervalSince1970: 1_797_500_000)
        let day = DayKey(date: now, timeZone: paris)
        var snapshot = WidgetSnapshot(day: day, timeZoneID: paris.identifier, generatedAt: now)
        snapshot.waterLiters = 1.0
        snapshot.waterRemainingLiters = 1.5
        let bumped = snapshot.addingPendingWater(liters: 0.25, at: now)
        XCTAssertEqual(bumped.waterLiters, 1.25)
        XCTAssertEqual(bumped.waterRemainingLiters, 1.5, "le reste reste celui de l'API")
        XCTAssertEqual(snapshot.addingPendingWater(liters: 0.25, at: now.addingTimeInterval(86_400 * 2)), snapshot,
                       "un instantané d'un autre jour n'est pas modifié")

        XCTAssertFalse(WidgetSnapshot.shouldReplace(bumped, withStaleRead: true, day: day))
        XCTAssertTrue(WidgetSnapshot.shouldReplace(bumped, withStaleRead: false, day: day))
        XCTAssertTrue(WidgetSnapshot.shouldReplace(bumped, withStaleRead: true, day: day.adding(days: 1)))
        XCTAssertTrue(WidgetSnapshot.shouldReplace(nil, withStaleRead: true, day: day))
    }
}
