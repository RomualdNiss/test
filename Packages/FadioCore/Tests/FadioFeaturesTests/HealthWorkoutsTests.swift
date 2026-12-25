import XCTest
@testable import FadioFeatures

private let paris = TimeZone(identifier: "Europe/Paris")!
private func day(_ text: String) -> DayKey { DayKey(text)! }
private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

/// Un faux Santé : ce qui y est écrit, et les séances qu'il refuse.
private final class FakeWriter: HealthWorkoutWriting, @unchecked Sendable {
    var isAvailable = true
    var canWrite = true
    var saved: [String: HealthWorkoutRecord] = [:]
    var saves: [String] = []
    var refused: Set<String> = []

    func requestAuthorization() async throws {}
    func save(_ record: HealthWorkoutRecord) async throws {
        if refused.contains(record.sessionId) { throw APIError(kind: .transport) }
        saves.append(record.sessionId)
        saved[record.sessionId] = record
    }
    func remove(sessionId: String) async throws { saved[sessionId] = nil }
}

private final class MemoryStore: HealthWorkoutsMemoryStore, @unchecked Sendable {
    var memories: [String: HealthWorkoutsMemory] = [:]
    func load(userID: String) -> HealthWorkoutsMemory { memories[userID] ?? HealthWorkoutsMemory() }
    func save(_ memory: HealthWorkoutsMemory, userID: String) { memories[userID] = memory }
}

@MainActor
final class HealthWorkoutsTests: XCTestCase {
    private let now = date("2026-12-17T20:00:00Z")
    private let today = day("2026-12-17")

    private func json(_ id: String, kcal: Int = 320, minutes: Int = 60, start: String = "2026-12-17T17:00:00.000Z",
                      day: String = "2026-12-17", exercises: String = "[]") -> String {
        """
        {"id":"\(id)","name":"Push","status":"completed","entryDate":"\(day)","startedAt":"\(start)",
         "totals":{"durationSec":\(minutes * 60)},"energy":{"activeCalories":\(kcal)},"exercises":\(exercises)}
        """
    }

    private func session(_ text: String) throws -> WorkoutSession {
        try JSONDecoder().decode(WorkoutSession.self, from: Data(text.utf8))
    }

    private func respond(_ sender: StubSender, _ sessions: [String], hasMore: Bool = false) {
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[\#(sessions.joined(separator: ","))],"hasMore":\#(hasMore)}"#)
    }

    private func make() -> (HealthWorkoutsController, FakeWriter, MemoryStore, StubSender, CachingReader) {
        let writer = FakeWriter()
        let store = MemoryStore()
        let sender = StubSender()
        let clock = now
        let controller = HealthWorkoutsController(writer: writer, store: store, now: { clock })
        controller.configure(userID: "u1")
        return (controller, writer, store, sender, FadioContext.stub(sender, now: { clock }, timeZone: paris).reader)
    }

    func testRecordKeepsTimesDurationAndCalories() async throws {
        let record = try XCTUnwrap(HealthWorkoutRecord(session: session(json("s1")), now: now))
        XCTAssertEqual(record.start, date("2026-12-17T17:00:00Z"))
        XCTAssertEqual(record.end, date("2026-12-17T18:00:00Z"))
        XCTAssertEqual(record.activeCalories, 320)

        XCTAssertNil(HealthWorkoutRecord(session: try session(json("s1", minutes: 0)), now: now), "sans durée, rien à écrire")
        XCTAssertNil(HealthWorkoutRecord(session: try session(json("s1", minutes: 240)), now: now), "elle finirait dans le futur")
        XCTAssertNil(HealthWorkoutRecord(session: try session(json("s1").replacingOccurrences(of: "completed", with: "planned")), now: now))
    }

    func testKindComesFromWhatWasDone() async throws {
        func exercise(_ name: String, _ category: String, _ set: String) -> String {
            #"{"id":"\#(name)","exercise":{"id":"\#(name)","name":"\#(name)","category":"\#(category)"},"sets":[{"id":"x","completed":true,\#(set)}]}"#
        }
        func kind(_ list: String...) throws -> HealthWorkoutRecord.Kind {
            HealthWorkoutRecord.kind(try session(json("s", exercises: "[\(list.joined(separator: ","))]")))
        }
        let bench = exercise("Développé couché", "strength", #""reps":8,"weightKg":80"#)
        let bike = exercise("Vélo", "cardio", #""durationSec":1200"#)
        let walk = exercise("Tapis de course", "cardio", #""durationSec":1800,"distanceKm":2.5"#)
        XCTAssertEqual(try kind(bench, bike), .strength, "un échauffement à vélo reste une séance de musculation")
        XCTAssertEqual(try kind(bike), .cycling)
        XCTAssertEqual(try kind(walk), .walking, "5 km/h")
        XCTAssertEqual(try kind(exercise("Tapis de course", "cardio", #""durationSec":1800,"distanceKm":5"#)), .running, "10 km/h")
        XCTAssertEqual(try kind(bike, walk), .mixedCardio)
        XCTAssertEqual(try kind(), .strength)
    }

    func testWritesOnceThenOnlyWhatChanged() async throws {
        let (controller, writer, _, sender, reader) = make()
        respond(sender, [json("s1")])
        await controller.sync(today: today, using: reader)
        XCTAssertTrue(sender.requests.isEmpty, "désactivé : rien n'est lu")

        await controller.enable(today: today, using: reader)
        XCTAssertEqual(controller.state, .done(written: 1))
        await controller.sync(today: today, using: reader)
        XCTAssertEqual(writer.saves, ["s1"], "jamais deux fois la même séance")

        respond(sender, [json("s1", kcal: 400)])
        await controller.sync(today: today, using: reader)
        XCTAssertEqual(writer.saves, ["s1", "s1"])
        XCTAssertEqual(writer.saved["s1"]?.activeCalories, 400)
    }

    func testDeletedSessionLeavesHealthButACutListProvesNothing() async throws {
        let (controller, writer, _, sender, reader) = make()
        respond(sender, [json("s1"), json("s2", start: "2026-12-17T10:00:00.000Z")])
        await controller.enable(today: today, using: reader)
        XCTAssertEqual(writer.saves, ["s2", "s1"], "dans l'ordre de la journée")

        respond(sender, [json("s1")], hasMore: true)
        await controller.sync(today: today, using: reader)
        XCTAssertNotNil(writer.saved["s2"])
        respond(sender, [json("s1")])
        await controller.sync(today: today, using: reader)
        XCTAssertNil(writer.saved["s2"])
        XCTAssertNil(controller.memory.written["s2"])
    }

    func testRefusedSessionIsRetriedAndDoesNotBlockTheOthers() async throws {
        let (controller, writer, _, sender, reader) = make()
        writer.refused = ["s2"]
        respond(sender, [json("s1"), json("s2", start: "2026-12-17T10:00:00.000Z")])
        await controller.enable(today: today, using: reader)
        XCTAssertNotNil(writer.saved["s1"])
        guard case .failed = controller.state else { return XCTFail("l'échec doit se voir") }

        writer.refused = []
        await controller.sync(today: today, using: reader)
        XCTAssertNotNil(writer.saved["s2"])
        XCTAssertEqual(controller.state, .done(written: 1))
    }

    func testRefusalInHealthLeavesTheSwitchOff() async throws {
        let (controller, writer, store, _, reader) = make()
        writer.canWrite = false
        await controller.enable(today: today, using: reader)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertEqual(controller.state, .denied)
        XCTAssertNil(store.memories["u1"])
    }

    func testHealthIsOfferedOnceAndOnlyForWhatIsMissing() async {
        func offer(available: Bool = true, offered: Bool = false, measures: Bool = false, workouts: Bool = false) -> HealthOffer? {
            HealthOffer(isAvailable: available, wasOffered: offered, importsMeasures: measures, exportsWorkouts: workouts)
        }
        XCTAssertEqual(offer()?.asksMeasures, true)
        XCTAssertEqual(offer()?.asksWorkouts, true)
        XCTAssertEqual(offer(measures: true)?.asksMeasures, false, "déjà relié : on ne propose que les séances")
        XCTAssertNil(offer(offered: true))
        XCTAssertNil(offer(measures: true, workouts: true))
        XCTAssertNil(offer(available: false))
    }

    func testEachAccountHasItsOwnSwitch() async throws {
        let (controller, _, _, sender, reader) = make()
        respond(sender, [])
        await controller.enable(today: today, using: reader)
        controller.configure(userID: "u2")
        XCTAssertFalse(controller.isEnabled)
        controller.configure(userID: "u1")
        XCTAssertTrue(controller.isEnabled)
    }
}

final class StreakJokerTests: XCTestCase {
    private let today = day("2026-12-17")

    private func streak(last: String?, joker: String? = nil) throws -> GamificationSummary.Streak {
        let fields = [last.map { #""lastSuccessDate":"\#($0)""# }, joker.map { #""graceUsedAt":"\#($0)""# }].compactMap { $0 }
        let text = "{" + ([#""streakType":"logging""#, #""currentCount":9"#] + fields).joined(separator: ",") + "}"
        return try JSONDecoder().decode(GamificationSummary.Streak.self, from: Data(text.utf8))
    }

    func testJokerFollowsTheServerRule() throws {
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-17"), today: today), .ready)
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-16"), today: today), .ready)
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-15"), today: today), .atStake)
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-14"), today: today), .lost, "deux jours manqués")
        XCTAssertNil(StreakJoker.of(try streak(last: nil), today: today))

        let recent = "2026-12-10T09:00:00.000Z"
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-17", joker: recent), today: today), .used(back: day("2026-12-24")))
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-15", joker: recent), today: today), .lost, "le joker a déjà servi")
        XCTAssertEqual(StreakJoker.of(try streak(last: "2026-12-15", joker: "2026-12-03T09:00:00.000Z"), today: today), .atStake, "14 jours après, il est revenu")
    }

    @MainActor
    func testALostStreakIsNoLongerShown() async throws {
        let sender = StubSender()
        let model = YouHomeModel(context: .stub(sender, now: { date("2026-12-17T09:00:00Z") }, timeZone: paris))
        func load(_ last: String) async {
            sender.respond("GET /gamification/summary", json: #"{"streaks":[{"streakType":"logging","currentCount":9,"lastSuccessDate":"\#(last)"}]}"#)
            await model.load()
        }
        await load("2026-12-10")
        XCTAssertNil(model.mainStreak, "le serveur garde l'ancien nombre, l'app ne le montre plus")
        XCTAssertEqual(model.streakJoker, .lost)
        await load("2026-12-15")
        XCTAssertEqual(model.mainStreak?.current, 9)
        XCTAssertEqual(model.streakJoker, .atStake)
    }

    func testSavedDayShowsInTheCalendar() throws {
        let saved = StreakJoker.savedDay(try streak(last: "2026-12-17", joker: "2026-12-15T18:00:00.000Z"), timeZone: paris)
        XCTAssertEqual(saved, day("2026-12-14"))
        let days = StreakCalendar.days(entries: [], workoutDays: [day("2026-12-15")], today: today, weekStart: day("2026-12-14"), jokerDay: saved)
        XCTAssertEqual(days[7].state, .joker)
        XCTAssertEqual(days[8].state, .workout)
        XCTAssertEqual(days[9].state, .empty)
    }
}

@MainActor
final class ProgressPhotosTests: XCTestCase {
    private func makeFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("fadio-\(UUID().uuidString)", isDirectory: true)
    }

    func testPhotosSurviveARelaunchInOrder() async throws {
        let root = makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = ProgressPhotoLibrary.folder(in: root, userID: "u1")
        let library = ProgressPhotoLibrary(folder: folder)
        XCTAssertTrue(library.photos.isEmpty)
        try library.add(jpeg: Data([2]), day: day("2026-12-10"), pose: .front)
        try library.add(jpeg: Data([1]), day: day("2026-09-01"), pose: .front)
        try library.add(jpeg: Data([3]), day: day("2026-12-12"), pose: .back)

        let again = ProgressPhotoLibrary(folder: folder)
        XCTAssertEqual(again.photos, library.photos)
        XCTAssertEqual(again.photos.map(\.day.rawValue), ["2026-12-12", "2026-12-10", "2026-09-01"])
        XCTAssertEqual(again.latestPose, .back)
        let ends = try XCTUnwrap(again.firstAndLast(pose: .front))
        XCTAssertEqual(try Data(contentsOf: again.url(for: ends.before)), Data([1]))
        XCTAssertEqual(try Data(contentsOf: again.url(for: ends.after)), Data([2]))
        XCTAssertNil(again.firstAndLast(pose: .back), "une seule photo ne se compare pas")
        XCTAssertTrue(ProgressPhotoLibrary(folder: ProgressPhotoLibrary.folder(in: root, userID: "u2")).photos.isEmpty, "chacun les siennes")
    }

    func testCorrectingAndDeleting() async throws {
        let root = makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProgressPhotoLibrary(folder: root)
        let photo = try library.add(jpeg: Data([7]), day: day("2026-12-10"), pose: .front)
        let fixed = try library.update(photo, day: day("2026-11-30"), pose: .side)
        XCTAssertEqual(library.photos, [fixed])
        XCTAssertEqual(try Data(contentsOf: library.url(for: fixed)), Data([7]))
        try library.remove(fixed)
        XCTAssertTrue(ProgressPhotoLibrary(folder: root).photos.isEmpty)
    }

    func testDateComesFromThePhoto() async {
        let today = day("2026-12-17")
        XCTAssertEqual(ProgressPhotoDate.day(exif: "2026:09:01 08:30:00", today: today), day("2026-09-01"))
        XCTAssertNil(ProgressPhotoDate.day(exif: "2027:01:01 00:00:00", today: today))
        XCTAssertNil(ProgressPhotoDate.day(exif: "0000:00:00 00:00:00", today: today))
        XCTAssertNil(ProgressPhotoDate.day(exif: nil, today: today))
    }
}
