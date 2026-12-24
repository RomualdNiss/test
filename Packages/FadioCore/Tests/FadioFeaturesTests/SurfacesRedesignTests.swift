import XCTest
@testable import FadioFeatures

// Lot 7 de la refonte : images partagées, visite guidée, Siri, actions rapides, affichage des widgets.

private let sessionJSON = #"""
{"id":"s1","name":"Push","entryDate":"2026-12-16T17:30:00.000Z","durationSec":3120,"exerciseCount":4,
 "energy":{"activeCalories":380.4},
 "exercises":[{"id":"e1","name":"Développé couché","sets":[
   {"id":"a","reps":10,"weightKg":20,"setType":"warmup","completed":true},
   {"id":"b","reps":8,"weightKg":80,"completed":true},
   {"id":"c","reps":8,"weightKg":80,"completed":false}]},
  {"id":"e2","name":"Dips","sets":[{"id":"d","reps":12,"completed":true}]}]}
"""#

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

final class SurfacesShareCardTests: XCTestCase {
    func testFormatsAreStoryAndSquareAt1080Pixels() {
        XCTAssertEqual(ShareImageFormat.story.pixelWidth, 1080)
        XCTAssertEqual(ShareImageFormat.story.pixelHeight, 1920)
        XCTAssertEqual(ShareImageFormat.square.pixelWidth, 1080)
        XCTAssertEqual(ShareImageFormat.square.pixelHeight, 1080)
        XCTAssertEqual(ShareImageFormat.story.aspectRatio, 9.0 / 16.0, accuracy: 0.0001)
        XCTAssertEqual(ShareImageFormat.square.aspectRatio, 1)
        XCTAssertGreaterThan(ShareImageFormat.story.maxStats, ShareImageFormat.square.maxStats)
    }

    func testStyles() {
        XCTAssertTrue(ShareImageStyle.sticker.isTransparent)
        XCTAssertFalse(ShareImageStyle.gradient.isTransparent)
        XCTAssertFalse(ShareImageStyle.light.usesLightText)
        XCTAssertTrue(ShareImageStyle.gradient.usesLightText)
    }

    func testWorkoutCardSumsOnlyCompletedWorkSetsAndKeepsServerValues() throws {
        let session = try decode(WorkoutSession.self, sessionJSON)
        let card = ShareCardContent.workout(session: session)
        XCTAssertEqual(card.kind, .workout)
        XCTAssertEqual(card.title, "Push")
        XCTAssertEqual(card.day, DayKey("2026-12-16"))
        XCTAssertEqual(card.mascot, .lift, "sans record : la mascotte soulève")
        XCTAssertNil(card.highlight)
        XCTAssertEqual(card.stats.map(\.kind), [.duration, .volume, .sets, .activeKcal])
        XCTAssertEqual(card.stats.first { $0.kind == .duration }?.value, 3120)
        XCTAssertEqual(card.stats.first { $0.kind == .volume }?.value, 640, "échauffement et série non faite exclus")
        XCTAssertEqual(card.stats.first { $0.kind == .sets }?.value, 2)
        XCTAssertEqual(card.stats.first { $0.kind == .activeKcal }?.value, 380, "dépense du serveur, arrondie")
    }

    func testWorkoutCardShowsTheBestRecordOfThisSession() throws {
        let session = try decode(WorkoutSession.self, sessionJSON)
        let records = try decode(PersonalRecordList.self, #"""
        {"prs":[{"id":"r1","exerciseName":"Développé couché","weightKg":80,"reps":8,"sessionId":"s1"},
                {"id":"r2","exerciseName":"Dips","weightKg":20,"reps":12,"sessionId":"s1"},
                {"id":"r3","exerciseName":"Squat","weightKg":140,"reps":3,"sessionId":"autre"}]}
        """#).records
        let card = ShareCardContent.workout(session: session, records: records)
        XCTAssertEqual(card.mascot, .celebrate)
        XCTAssertEqual(card.highlight, "Développé couché", "le record d'une autre séance est ignoré")
        XCTAssertEqual(card.stats.map(\.kind), [.duration, .volume, .recordSet, .sets, .activeKcal])
        let record = try XCTUnwrap(card.stats.first { $0.kind == .recordSet })
        XCTAssertEqual(record.value, 80)
        XCTAssertEqual(record.secondary, 8)
        XCTAssertEqual(card.stats(for: .square).map(\.kind), [.duration, .volume, .recordSet])
        XCTAssertEqual(card.stats(for: .story).count, 4)
    }

    func testWorkoutCardWithoutSummaryStillShares() {
        let card = ShareCardContent.workout(session: nil)
        XCTAssertNil(card.title)
        XCTAssertTrue(card.stats.isEmpty)
        XCTAssertEqual(card.mascot, .lift)
    }

    func testRecordCard() throws {
        let record = try decode(PersonalRecord.self, #"{"id":"r1","exerciseName":"Squat","weightKg":120,"reps":5,"e1rm":140,"achievedAt":"2026-12-10T18:00:00.000Z"}"#)
        let card = ShareCardContent.record(record)
        XCTAssertEqual(card.kind, .record)
        XCTAssertEqual(card.title, "Squat")
        XCTAssertEqual(card.day, DayKey("2026-12-10"))
        XCTAssertEqual(card.mascot, .celebrate)
        XCTAssertEqual(card.stats.first?.kind, .recordSet)
        XCTAssertEqual(card.stats.first?.value, 120)

        let oneRep = ShareCardContent.record(try decode(PersonalRecord.self, #"{"id":"r2","exerciseName":"Tractions","e1rm":95}"#))
        XCTAssertEqual(oneRep.stats.map(\.kind), [.recordOneRep])
    }

    func testRecapHidesTheWeightUnlessChosen() {
        let hidden = ShareCardContent.recap(period: .month, label: "Novembre 2026", sessions: 17, volumeKg: 112_000.4,
                                            records: 6, weightChangeKg: -1.9, showWeight: false)
        XCTAssertEqual(hidden.stats.map(\.kind), [.sessions, .volume, .records])
        XCTAssertEqual(hidden.mascot, .celebrate)
        XCTAssertEqual(hidden.period, .month)
        let shown = ShareCardContent.recap(period: .week, label: nil, sessions: 4, volumeKg: nil,
                                           records: 0, weightChangeKg: -0.5, showWeight: true)
        XCTAssertEqual(shown.stats.map(\.kind), [.sessions, .records, .weightChange])
        XCTAssertEqual(shown.stats.last?.value, -0.5)
        XCTAssertEqual(shown.mascot, .insights, "sans record : le bilan analyse")
    }

    @MainActor
    func testPreferencesRememberTheLastChoice() async {
        let store = InMemorySurfacesStore()
        let preferences = ShareImagePreferences(store: store)
        XCTAssertEqual(preferences.format, .story)
        XCTAssertEqual(preferences.style, .gradient)
        preferences.format = .square
        preferences.style = .sticker
        let again = ShareImagePreferences(store: store)
        XCTAssertEqual(again.format, .square)
        XCTAssertEqual(again.style, .sticker)
        store.setString("inconnu", for: "surfaces.share.format")
        XCTAssertEqual(again.format, .story, "valeur inconnue : retour au défaut")
    }

    @MainActor
    func testShareModelLoadsSessionAndItsRecordsAndKeepsChoices() async {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions/s1", json: #"{"session":\#(sessionJSON)}"#)
        sender.respond("GET /workouts/prs", json: #"{"prs":[{"id":"r1","exerciseName":"Développé couché","weightKg":80,"reps":8,"sessionId":"s1"},{"id":"r9","weightKg":200,"reps":1,"sessionId":"s0"}]}"#)
        let store = InMemorySurfacesStore()
        let model = ShareWorkoutModel(sessionID: "s1", context: .stub(sender), preferences: ShareImagePreferences(store: store))
        await model.load()
        XCTAssertEqual(model.records.map(\.id), ["r1"])
        XCTAssertEqual(model.card.highlight, "Développé couché")
        model.format = .square
        model.style = .light
        let preferences = ShareImagePreferences(store: store)
        XCTAssertEqual(preferences.format, .square)
        XCTAssertEqual(preferences.style, .light)
    }

    @MainActor
    func testDemoServesTheSharedSessionForScreenshots() async throws {
        let context = DemoServer.context(now: Date(), timeZone: try XCTUnwrap(TimeZone(identifier: "Europe/Paris")))
        let model = ShareWorkoutModel(sessionID: DemoData.shareDemoSessionID, context: context)
        await model.load()
        XCTAssertNil(model.session.error)
        XCTAssertEqual(model.session.value??.name, "Push")
        XCTAssertEqual(model.card.stats.first { $0.kind == .volume }?.value, 2390)
        XCTAssertEqual(model.card.stats.first { $0.kind == .sets }?.value, 8)
    }

    @MainActor
    func testShareModelOfflineStillHasACard() async {
        let model = ShareWorkoutModel(sessionID: "s1", context: .stub())
        await model.load()
        XCTAssertTrue(model.records.isEmpty)
        XCTAssertEqual(model.card.kind, .workout)
        XCTAssertEqual(model.format, .story)
    }
}

final class SurfacesGuidedTourTests: XCTestCase {
    @MainActor
    func testTourShowsOnceAfterOnboarding() async {
        let store = InMemorySurfacesStore()
        let tour = GuidedTour(store: store)
        XCTAssertFalse(tour.startIfPending(), "sans onboarding sur cet iPhone, pas de visite")
        tour.scheduleAfterOnboarding()
        XCTAssertTrue(tour.isPending)
        XCTAssertTrue(tour.startIfPending())
        XCTAssertEqual(tour.step, .goals)
        XCTAssertFalse(tour.startIfPending(), "déjà ouverte")
        XCTAssertEqual(tour.count, 4)
        tour.next()
        XCTAssertEqual(tour.step, .actions)
        XCTAssertEqual(tour.index, 1)
        tour.next()
        tour.next()
        XCTAssertEqual(tour.step, .profile)
        XCTAssertTrue(tour.isLastStep)
        tour.next()
        XCTAssertNil(tour.step)
        XCTAssertTrue(tour.hasBeenSeen)

        let relaunched = GuidedTour(store: store)
        XCTAssertFalse(relaunched.startIfPending(), "une seule fois par iPhone")
        relaunched.scheduleAfterOnboarding()
        XCTAssertFalse(relaunched.isPending, "un nouvel onboarding ne la remontre pas")
    }

    @MainActor
    func testSkippingEndsTheTourForGoodButReplayStillWorks() async {
        let store = InMemorySurfacesStore()
        let tour = GuidedTour(store: store)
        tour.scheduleAfterOnboarding()
        tour.startIfPending()
        tour.finish()
        XCTAssertNil(tour.step)
        XCTAssertFalse(GuidedTour(store: store).isPending)
        tour.replay()
        XCTAssertEqual(tour.step, .goals)
    }

    func testStepsHaveAMascotAndAPlace() {
        XCTAssertEqual(GuidedTourStep.allCases.map(\.mascotName), ["hello", "tip", "letsgo", "thumbs"])
        XCTAssertFalse(GuidedTourStep.goals.isNearBottom)
        XCTAssertTrue(GuidedTourStep.tabs.isNearBottom)
    }
}

final class SurfacesSiriAndQuickActionTests: XCTestCase {
    func testSectionsFollowTheNewNavigation() {
        XCTAssertEqual(SurfaceSection.allCases.map(\.link), [.today, .training, .nutrition, .social, .profile])
        XCTAssertEqual(SurfaceSection.profile.link.url.absoluteString, "fadiotest://profile")
        XCTAssertEqual(SurfaceSection.training.titleKey, "surfaces.section.training")
        XCTAssertEqual(SurfaceSection.nutrition.symbolName, "fork.knife")
    }

    func testQuickActionSubtitles() {
        XCTAssertEqual(QuickAction.workout.subtitleKey(hasLiveWorkout: true), "surfaces.quick.workout.resume.subtitle")
        XCTAssertEqual(QuickAction.workout.subtitleKey(hasLiveWorkout: false), "surfaces.quick.workout.start.subtitle")
        XCTAssertEqual(Set(QuickAction.allCases.map { $0.subtitleKey(hasLiveWorkout: false) }).count, QuickAction.allCases.count)
    }
}

final class SurfacesWidgetDisplayTests: XCTestCase {
    private func snapshot(_ action: WidgetSnapshot.NextAction, kcalIn: Double? = nil, goal: Double? = nil,
                          status: String? = nil) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(day: DayKey("2026-12-16")!, timeZoneID: "Europe/Paris", generatedAt: Date(), nextAction: action)
        snapshot.kcalIn = kcalIn
        snapshot.kcalGoal = goal
        snapshot.kcalStatus = status
        return snapshot
    }

    func testMascotFollowsTheNextAction() {
        XCTAssertEqual(snapshot(.resumeWorkout).mascot, .letsgo)
        XCTAssertEqual(snapshot(.drinkWater).mascot, .hydrate)
        XCTAssertEqual(snapshot(.allSet).mascot, .celebrate)
        XCTAssertEqual(snapshot(.logMeal).mascot, .apple)
        XCTAssertEqual(snapshot(.weighIn, kcalIn: 2600, goal: 2400, status: "over").mascot, .tip)
    }

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testANewDayStartsEmptyWithItsGoals() {
        var yesterday = snapshot(.allSet, kcalIn: 4186, goal: 3228, status: "over")
        yesterday.kcalRemaining = -958
        yesterday.waterLiters = 3.5
        yesterday.waterGoalLiters = 3.5
        yesterday.steps = 6427
        yesterday.stepsGoal = 12_500
        yesterday.proteinGrams = 180
        yesterday.proteinGoalGrams = 165
        yesterday.weightKg = 74
        XCTAssertEqual(yesterday.displayed(at: date("2026-12-16T15:00:00Z")), yesterday, "le jour même, rien ne change")

        // 23:30 UTC = 00:30 à Paris, le lendemain.
        let fresh = yesterday.displayed(at: date("2026-12-16T23:30:00Z"))
        XCTAssertEqual(fresh.day, DayKey("2026-12-17"))
        XCTAssertTrue(fresh.isNewDay)
        XCTAssertNil(fresh.waterLiters)
        XCTAssertNil(fresh.steps)
        XCTAssertNil(fresh.proteinGrams)
        XCTAssertNil(fresh.weightKg)
        XCTAssertEqual(fresh.waterGoalLiters, 3.5)
        XCTAssertEqual(fresh.stepsGoal, 12_500)
        XCTAssertEqual(fresh.proteinGoalGrams, 165)
        XCTAssertNil(fresh.kcalGoal, "le bonus d'activité d'hier ne vaut pas pour aujourd'hui")
        XCTAssertNil(fresh.kcalRemaining)
        XCTAssertFalse(fresh.isOverKcal)
        XCTAssertEqual(fresh.nextAction, .drinkWater)
        XCTAssertEqual(yesterday.displayed(at: date("2026-12-17T07:00:00Z")).nextAction, .weighIn, "8 h à Paris")
        XCTAssertEqual(fresh.addingPendingWater(liters: 0.25, at: date("2026-12-16T23:31:00Z")).waterLiters, 0.25)
    }

    func testTheWidgetKnowsWhenItChanges() {
        let changes = snapshot(.allSet).changes(after: date("2026-12-16T15:00:00Z"))
        XCTAssertEqual(changes, ["2026-12-16T23:00:00Z", "2026-12-17T04:00:00Z", "2026-12-17T10:00:00Z", "2026-12-17T13:00:00Z"].map(date))
    }

    func testOldSnapshotsStillLoad() throws {
        let json = #"{"version":1,"day":"2026-12-16","timeZoneID":"Europe/Paris","generatedAt":"2026-12-16T10:00:00Z","nextAction":"allSet"}"#
        let old = try WidgetSnapshotStore.decoder.decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertFalse(old.isNewDay)
    }

    func testFractions() {
        var value = snapshot(.allSet, kcalIn: 1200, goal: 2400)
        value.waterLiters = 3
        value.waterGoalLiters = 2.5
        XCTAssertEqual(value.kcalFraction, 0.5)
        XCTAssertEqual(value.waterFraction, 1, "plafonnée à 1")
        XCTAssertNil(value.stepsFraction)
    }
}
