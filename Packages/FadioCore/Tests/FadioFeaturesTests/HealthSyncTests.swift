import XCTest
@testable import FadioFeatures

private let paris = TimeZone(identifier: "Europe/Paris")!

private func date(_ iso: String) -> Date {
    let formatter = ISO8601DateFormatter()
    return formatter.date(from: iso)!
}

private func day(_ text: String) -> DayKey { DayKey(text)! }

/// Un faux Santé : des pas par jour et des pesées, et le compte des demandes d'accès.
private final class FakeHealth: HealthDataSource, @unchecked Sendable {
    var isAvailable = true
    var steps: [DayKey: Double] = [:]
    var weightSamples: [HealthWeightSample] = []
    var authorizationRequests = 0
    var readFrom: Date?

    func requestAuthorization() async throws { authorizationRequests += 1 }

    func dailySteps(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [DayKey: Double] {
        readFrom = start
        return steps
    }

    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample] { weightSamples }
}

private final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

final class HealthSyncPlannerTests: XCTestCase {
    func testFirstSyncReadsThirtyDays() {
        let window = HealthSyncPlanner.window(lastSync: nil, now: date("2026-12-17T10:00:00Z"), timeZone: paris)
        XCTAssertEqual(window, day("2026-11-18")...day("2026-12-17"))
    }

    func testLaterSyncReadsFromLastSyncMinusTwoDays() {
        let window = HealthSyncPlanner.window(lastSync: date("2026-12-15T08:00:00Z"), now: date("2026-12-17T10:00:00Z"), timeZone: paris)
        XCTAssertEqual(window, day("2026-12-13")...day("2026-12-17"))
    }

    func testOldLastSyncIsCappedToAMonth() {
        let window = HealthSyncPlanner.window(lastSync: date("2026-01-01T08:00:00Z"), now: date("2026-12-17T10:00:00Z"), timeZone: paris)
        XCTAssertEqual(window.lowerBound, day("2026-11-18"))
    }

    func testDayBoundariesFollowTheProfileTimeZone() {
        // 23:30 UTC le 15 = 00:30 à Paris le 16.
        let window = day("2026-12-10")...day("2026-12-17")
        let entries = HealthSyncPlanner.entries(steps: [:], weights: [HealthWeightSample(date: date("2026-12-15T23:30:00Z"), kilograms: 80.4)],
                                                window: window, timeZone: paris)
        XCTAssertEqual(entries, [HealthIngestEntry(date: day("2026-12-16"), weight: 80.4)])
    }

    func testLatestWeighInOfTheDayWins() {
        let window = day("2026-12-10")...day("2026-12-17")
        let weights = [
            HealthWeightSample(date: date("2026-12-16T18:00:00Z"), kilograms: 81.0),
            HealthWeightSample(date: date("2026-12-16T06:00:00Z"), kilograms: 80.2),
        ]
        let entries = HealthSyncPlanner.entries(steps: [day("2026-12-16"): 10432.4], weights: weights, window: window, timeZone: paris)
        XCTAssertEqual(entries, [HealthIngestEntry(date: day("2026-12-16"), steps: 10432, weight: 81.0)])
    }

    func testUnknownStaysUnknownAndOutsideDaysAreDropped() {
        let window = day("2026-12-10")...day("2026-12-17")
        let steps: [DayKey: Double] = [day("2026-12-11"): 0, day("2026-12-12"): 5000, day("2026-12-01"): 9000]
        let weights = [HealthWeightSample(date: date("2026-12-13T08:00:00Z"), kilograms: 2000)]
        let entries = HealthSyncPlanner.entries(steps: steps, weights: weights, window: window, timeZone: paris)
        XCTAssertEqual(entries, [HealthIngestEntry(date: day("2026-12-12"), steps: 5000)])
        XCTAssertNil(entries.first?.weight)
    }

    func testUnchangedDaysAreNotSentAgain() {
        let a = HealthIngestEntry(date: day("2026-12-15"), steps: 8000)
        let b = HealthIngestEntry(date: day("2026-12-16"), steps: 9000, weight: 80.5)
        var memory = HealthSyncMemory(enabled: true)
        memory.sent[a.date.rawValue] = HealthSyncPlanner.digest(a)
        memory.sent[b.date.rawValue] = HealthSyncPlanner.digest(HealthIngestEntry(date: b.date, steps: 7000, weight: 80.5))
        XCTAssertEqual(HealthSyncPlanner.unsent([a, b], memory: memory), [b])
    }

    func testBatchesStayUnderTheRateLimit() {
        let start = day("2026-01-01")
        let entries = (0..<70).map { HealthIngestEntry(date: start.adding(days: $0), steps: 1000 + $0) }
        let batches = HealthIngestPayload(entries: entries).batches(maxEntries: HealthSyncPlanner.batchSize)
        XCTAssertEqual(batches.map(\.entries.count), [31, 31, 8])
    }

    func testPruneForgetsOldDays() {
        var memory = HealthSyncMemory(enabled: true, sent: ["2026-01-01": "1|-", "2026-12-16": "2|-", "garbage": "x"])
        memory.prune(before: day("2026-10-01"))
        XCTAssertEqual(memory.sent, ["2026-12-16": "2|-"])
    }

    func testUserDefaultsStoreRoundTrip() {
        let defaults = UserDefaults(suiteName: "HealthSyncPlannerTests-\(UUID().uuidString)")!
        let store = UserDefaultsHealthMemoryStore(defaults: defaults)
        let memory = HealthSyncMemory(enabled: true, lastSyncAt: date("2026-12-17T10:00:00Z"), sent: ["2026-12-16": "1|80.00"])
        store.save(memory, userID: "u1")
        XCTAssertEqual(store.load(userID: "u1"), memory)
        XCTAssertEqual(store.load(userID: "u2"), HealthSyncMemory())
        store.remove(userID: "u1")
        XCTAssertEqual(store.load(userID: "u1"), HealthSyncMemory())
    }
}

final class HealthSyncControllerTests: XCTestCase {
    private func make(_ health: FakeHealth, clock: Clock, store: MemoryHealthMemoryStore = MemoryHealthMemoryStore()) async -> HealthSyncController {
        await MainActor.run {
            HealthSyncController(source: health, store: store, minimumInterval: 15 * 60, now: { clock.now })
        }
    }

    @MainActor
    func testEnableAsksAccessThenSendsTheMonth() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-16"): 10432]
        health.weightSamples = [HealthWeightSample(date: date("2026-12-16T07:00:00Z"), kilograms: 81.2)]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true,"accepted":1}"#)
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)
        controller.configure(userID: "u1")
        XCTAssertFalse(controller.isEnabled)

        await controller.enable(timeZone: paris, using: context.reader)

        XCTAssertEqual(health.authorizationRequests, 1)
        XCTAssertTrue(controller.isEnabled)
        XCTAssertEqual(controller.state, .done(sentDays: 1))
        XCTAssertEqual(controller.lastSyncAt, clock.now)
        let requests = sender.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(String(data: requests[0].body ?? Data(), encoding: .utf8),
                       #"{"entries":[{"date":"2026-12-16","steps":10432,"weight":81.2}]}"#)
        XCTAssertNotNil(requests[0].idempotencyKey)
        XCTAssertEqual(health.readFrom, HealthSyncPlanner.startOfDay(day("2026-11-18"), timeZone: paris))
    }

    @MainActor
    func testNothingNewMeansNothingSentAndThrottleIsRespected() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-16"): 10432]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true}"#)
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 1)

        clock.now = clock.now.addingTimeInterval(5 * 60)
        XCTAssertFalse(controller.isDue(at: clock.now))
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 1)

        clock.now = clock.now.addingTimeInterval(20 * 60)
        XCTAssertTrue(controller.isDue(at: clock.now))
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 1, "journée inchangée : rien n'est renvoyé")
        XCTAssertEqual(controller.state, .done(sentDays: 0))

        health.steps[day("2026-12-17")] = 1200
        await controller.sync(timeZone: paris, using: context.reader, force: true)
        XCTAssertEqual(sender.requests.count, 2)
        XCTAssertEqual(String(data: sender.requests[1].body ?? Data(), encoding: .utf8),
                       #"{"entries":[{"date":"2026-12-17","steps":1200}]}"#)
    }

    @MainActor
    func testRateLimitKeepsTheDayForNextTime() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-16"): 10432]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", status: 429, json: #"{"error":"rate-limited"}"#)
        let context = FadioContext.stub(sender)
        let store = MemoryHealthMemoryStore()
        let controller = await make(health, clock: clock, store: store)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)

        guard case .failed(let error) = controller.state else { return XCTFail("échec attendu") }
        XCTAssertEqual(error.kind, .rateLimited)
        XCTAssertNil(controller.lastSyncAt)
        XCTAssertTrue(store.load(userID: "u1").sent.isEmpty)
        XCTAssertTrue(controller.isDue(at: clock.now))
    }

    @MainActor
    func testHealthSignalSyncsAtOnceAndScreensAreTold() async throws {
        // Le matin, 3 000 pas partent. Santé reçoit ensuite les pas de la montre : son signal fait partir
        // la synchro sans attendre l'anti-rafale, et les écrans savent qu'il faut relire.
        let health = FakeHealth()
        health.steps = [day("2026-12-17"): 3000]
        let clock = Clock(date("2026-12-17T08:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true}"#)
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)
        XCTAssertEqual(controller.deliveries, 1)

        clock.now = clock.now.addingTimeInterval(60)
        XCTAssertFalse(controller.isDue(at: clock.now), "anti-rafale")
        health.steps[day("2026-12-17")] = 8000
        controller.healthDataChanged()
        XCTAssertTrue(controller.isDue(at: clock.now))
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)

        XCTAssertEqual(sender.requests.count, 2)
        XCTAssertEqual(String(data: sender.requests[1].body ?? Data(), encoding: .utf8),
                       #"{"entries":[{"date":"2026-12-17","steps":8000}]}"#)
        XCTAssertEqual(controller.deliveries, 2)
        XCTAssertFalse(controller.changePending)
    }

    @MainActor
    func testLaunchAlwaysSyncsWhateverTheLastSync() async throws {
        // La dernière synchro réussie date de 2 minutes (autre lancement) : un nouveau lancement relit Santé.
        let health = FakeHealth()
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let store = MemoryHealthMemoryStore()
        store.save(HealthSyncMemory(enabled: true, lastSyncAt: clock.now.addingTimeInterval(-120)), userID: "u1")
        let controller = await make(health, clock: clock, store: store)
        controller.configure(userID: "u1")
        XCTAssertTrue(controller.isDue(at: clock.now))
    }

    @MainActor
    func testWeightDeletedFromHealthIsSentOnce() async throws {
        let health = FakeHealth()
        health.weightSamples = [HealthWeightSample(date: date("2026-12-17T06:30:00Z"), kilograms: 78.4)]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true}"#)
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 1)

        // La pesée est effacée dans Santé.
        health.weightSamples = []
        controller.healthDataChanged()
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 2)
        XCTAssertEqual(String(data: sender.requests[1].body ?? Data(), encoding: .utf8),
                       #"{"entries":[{"date":"2026-12-17","weightRemoved":78.4}]}"#)

        // Une seule fois : ensuite, le jour est à jour.
        controller.healthDataChanged()
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertEqual(sender.requests.count, 2)
    }

    @MainActor
    func testFailureIsDatedApartAndRetriedAtNextOccasion() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-17"): 3000]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", status: 503, json: #"{"error":"unavailable"}"#)
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)

        XCTAssertNil(controller.lastSyncAt, "une tentative ratée ne date pas la dernière synchro")
        XCTAssertEqual(controller.lastFailureAt, clock.now)
        XCTAssertEqual(controller.deliveries, 0)
        clock.now = clock.now.addingTimeInterval(5)
        XCTAssertTrue(controller.isDue(at: clock.now), "l'échec se rattrape à la prochaine occasion")

        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true}"#)
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertEqual(controller.lastSyncAt, clock.now)
        XCTAssertNil(controller.lastFailureAt)
    }

    @MainActor
    func testDisabledOrSignedOutSendsNothing() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-16"): 10432]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        let context = FadioContext.stub(sender)
        let controller = await make(health, clock: clock)

        await controller.sync(timeZone: paris, using: context.reader, force: true)
        controller.configure(userID: "u1")
        await controller.syncIfNeeded(timeZone: paris, using: context.reader)
        XCTAssertTrue(sender.requests.isEmpty)
        XCTAssertEqual(health.authorizationRequests, 0, "l'accès à Santé n'est demandé qu'à l'activation")
    }

    @MainActor
    func testDisableForgetsAndAccountsAreSeparate() async throws {
        let health = FakeHealth()
        health.steps = [day("2026-12-16"): 10432]
        let clock = Clock(date("2026-12-17T10:00:00Z"))
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/ingest", json: #"{"ok":true}"#)
        let context = FadioContext.stub(sender)
        let store = MemoryHealthMemoryStore()
        let controller = await make(health, clock: clock, store: store)
        controller.configure(userID: "u1")
        await controller.enable(timeZone: paris, using: context.reader)
        XCTAssertTrue(store.load(userID: "u1").enabled)

        controller.configure(userID: "u2")
        XCTAssertFalse(controller.isEnabled)
        controller.configure(userID: "u1")
        XCTAssertTrue(controller.isEnabled)

        controller.disable()
        XCTAssertFalse(controller.isEnabled)
        XCTAssertNil(store.load(userID: "u1").lastSyncAt)
    }

    @MainActor
    func testUnavailableHealth() async throws {
        let health = FakeHealth()
        health.isAvailable = false
        let controller = await make(health, clock: Clock(Date()))
        controller.configure(userID: "u1")
        XCTAssertEqual(controller.state, .unavailable)
        await controller.enable(timeZone: paris, using: FadioContext.stub().reader)
        XCTAssertEqual(health.authorizationRequests, 0)
    }
}
