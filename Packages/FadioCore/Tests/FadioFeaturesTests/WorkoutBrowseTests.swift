import XCTest
@testable import FadioFeatures

/// Transport qui rend des réponses brutes (statut, en-têtes) pour l'ETag du catalogue.
final class RawAPI: APISending, @unchecked Sendable {
    private let lock = NSLock()
    var responses: [HTTPResponse] = []
    private(set) var sent: [APIRequest] = []

    func send(_ request: APIRequest) async throws -> HTTPResponse {
        try lock.withLock {
            sent.append(request)
            guard !responses.isEmpty else { throw APIError(kind: .transport) }
            return responses.removeFirst()
        }
    }
}

final class WorkoutBrowseTests: XCTestCase {
    private let catalog = #"{"exercises":[{"id":"1","name":"Développé couché","category":"strength","primaryMuscle":"chest","equipment":"barbell"},{"id":"2","name":"Squat","category":"strength","primaryMuscle":"quads","equipment":"barbell"},{"id":"3","name":"Écarté poulie","category":"strength","primaryMuscle":"chest","secondaryMuscles":["shoulders"],"equipment":"cable"},{"id":"4","name":"Vieux","archived":true}]}"#

    @MainActor
    func testCatalogKeepsETagAndUses304() async throws {
        let api = RawAPI()
        api.responses = [HTTPResponse(status: 200, headers: ["etag": "\"v1\""], body: Data(catalog.utf8))]
        let persistence = MemoryExerciseCatalogPersistence()
        let context = FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache()), writer: RecordingWriter())
        let model = ExerciseCatalogModel(context: context, persistence: persistence)
        await model.refresh()
        XCTAssertEqual(model.exercises.map(\.id), ["1", "3", "2"], "trié par nom, archivés cachés")

        // Nouveau lancement : le catalogue gardé s'affiche tout de suite, puis 304.
        api.responses = [HTTPResponse(status: 304, headers: ["etag": "\"v1\""])]
        let again = ExerciseCatalogModel(context: context, persistence: persistence)
        XCTAssertEqual(again.exercises.count, 3)
        await again.refresh()
        XCTAssertEqual(api.sent.last?.headers["If-None-Match"], "\"v1\"")
        XCTAssertEqual(again.exercises.count, 3)

        // Hors ligne : on garde le catalogue, marqué ancien.
        await again.refresh()
        XCTAssertTrue(again.isStale)
        XCTAssertNil(again.error)
    }

    @MainActor
    func testCatalogFiltersFoldAccentsAndMuscles() async throws {
        let api = RawAPI()
        api.responses = [HTTPResponse(status: 200, body: Data(catalog.utf8))]
        let model = ExerciseCatalogModel(context: FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache()), writer: RecordingWriter()),
                                         persistence: MemoryExerciseCatalogPersistence())
        await model.refresh()
        model.searchText = "ecarte"
        XCTAssertEqual(model.exercises.map(\.id), ["3"])
        model.searchText = ""
        model.muscle = "shoulders"
        XCTAssertEqual(model.exercises.map(\.id), ["3"])
        model.muscle = nil
        model.equipment = "barbell"
        XCTAssertEqual(model.exercises.map(\.id), ["1", "2"])
        XCTAssertEqual(model.muscles, ["chest", "quads"])
    }

    @MainActor
    func testCustomExerciseIsUsableBeforeSync() async throws {
        let writer = RecordingWriter()
        let model = ExerciseCatalogModel(context: .stub(writer: writer), persistence: MemoryExerciseCatalogPersistence())
        let exercise = try await model.createCustom(name: "  Tirage landmine ", category: .strength, primaryMuscle: "back", equipment: nil)
        XCTAssertEqual(exercise.name, "Tirage landmine")
        XCTAssertNotNil(LocalID(rawValue: exercise.id))
        XCTAssertEqual(writer.writes.first?.produces?.jsonPointer, "/exercise/id")
        model.onlyCustom = true
        XCTAssertEqual(model.exercises.map(\.id), [exercise.id])
        do {
            _ = try await model.createCustom(name: "  ", category: nil, primaryMuscle: nil, equipment: nil)
            XCTFail("un nom vide est refusé")
        } catch {}
    }

    @MainActor
    func testRoutineEditorChainsDayAndExerciseCreation() async throws {
        let writer = RecordingWriter()
        let programs = ProgramsModel(context: .stub(writer: writer))
        let routineId = try await programs.create(name: "Full body")
        XCTAssertEqual(programs.visible.map(\.name), ["Full body"])

        let editor = RoutineEditorModel(context: .stub(writer: writer), routineId: routineId)
        await editor.load()
        let dayId = try await editor.addDay(name: "Jour A")
        try await editor.addExercise(Exercise(id: "squat", name: "Squat"), to: dayId, sets: 4, repMin: 5, repMax: 5, restSec: 180)
        XCTAssertEqual(editor.days.first?.exercises?.first?.target, SetTarget(sets: 4, reps: .exact(5)))

        let paths = writer.writes.map(\.request.path)
        XCTAssertEqual(paths, ["/workouts/routines", "/workouts/routines/\(routineId)/days", "/workouts/routines/days/\(dayId)/exercises"])
        XCTAssertEqual(writer.writes[1].produces?.jsonPointer, "/day/id")

        let item = try XCTUnwrap(editor.days.first?.exercises?.first)
        try await editor.updateTarget(item, in: dayId, sets: 3, repMin: 8, repMax: 12, restSec: 90)
        XCTAssertEqual(editor.days.first?.exercises?.first?.target, SetTarget(sets: 3, reps: .range(8, 12)))
        try await editor.removeExercise(item, from: dayId)
        XCTAssertEqual(editor.days.first?.exercises?.count, 0)
        try await editor.deleteDay(dayId)
        XCTAssertTrue(editor.days.isEmpty)
    }

    @MainActor
    func testScheduleSendsSortedWeekdays() async throws {
        let writer = RecordingWriter()
        let model = ScheduleModel(context: .stub(writer: writer), routineId: "r1")
        model.toggle(3)
        model.toggle(7)
        model.weeks = 27
        XCTAssertFalse(model.canSave)
        model.weeks = 6
        XCTAssertEqual(model.sessionCount, 18)
        try await model.save(label: nil)
        let body = try XCTUnwrap(writer.writes.first?.request.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["weekdays"] as? [Int], [0, 1, 5])
        XCTAssertEqual(json["weeks"] as? Int, 6)
        XCTAssertEqual(json["routineId"] as? String, "r1")
        XCTAssertTrue(model.isSaved)
    }

    @MainActor
    func testHistoryPagesAndGroupsByMonth() async throws {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"a","entryDate":"2026-12-10"},{"id":"b","entryDate":"2026-11-28"}],"hasMore":true,"nextCursor":"c2"}"#)
        let model = WorkoutHistoryModel(context: .stub(sender))
        await model.load()
        XCTAssertEqual(model.sessions.map(\.id), ["a", "b"])
        XCTAssertTrue(model.hasMore)
        XCTAssertEqual(sender.requests.first?.query["status"], "completed")

        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"b","entryDate":"2026-11-28"},{"id":"c","entryDate":"2026-11-02"}],"hasMore":false}"#)
        await model.loadMore()
        XCTAssertEqual(sender.requests.last?.query["cursor"], "c2")
        XCTAssertEqual(model.sessions.map(\.id), ["a", "b", "c"], "sans doublon")
        XCTAssertFalse(model.hasMore)
        XCTAssertEqual(model.byMonth.map(\.month), ["2026-12", "2026-11"])
    }

    @MainActor
    func testHistoryReadsWhatEachSessionTrained() async throws {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"a","entryDate":"2026-12-10"},{"id":"b","entryDate":"2026-11-28"}],"hasMore":false}"#)
        let model = WorkoutHistoryModel(context: .stub(sender))
        await model.load()
        XCTAssertTrue(model.focus.isEmpty)

        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"a","exercises":[{"id":"e","exercise":{"id":"x","name":"Squat","category":"strength","primaryMuscles":["quads"]},"sets":[{"id":"1","reps":8,"weightKg":80,"completed":true}]}]},{"id":"b","exercises":[{"id":"f","sets":[{"id":"2","durationSec":1800,"distanceKm":5,"completed":true}]}]}]}"#)
        await model.loadFocus()
        XCTAssertEqual(sender.requests.last?.query["view"], "full")
        XCTAssertEqual(sender.requests.last?.query["from"], "2026-11-28")
        XCTAssertEqual(sender.requests.last?.query["to"], "2026-12-10")
        XCTAssertEqual(model.focus["a"]?.muscles.map(\.group), [.quads])
        XCTAssertEqual(model.focus["a"]?.isCardio, false)
        XCTAssertEqual(model.focus["b"]?.isCardio, true)

        let count = sender.requests.count
        await model.loadFocus()
        XCTAssertEqual(sender.requests.count, count, "déjà connu : rien à relire")
    }

    @MainActor
    func testSummaryReadsServerSessionAndItsRecords() async throws {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions/s1", json: #"{"session":{"id":"s1","name":"Push","durationSec":3000,"exercises":[{"id":"e","sets":[{"id":"1","reps":8,"weightKg":80,"completed":true},{"id":"2","reps":10,"weightKg":20,"setType":"warmup","completed":true},{"id":"3","reps":8,"completed":false}]}]}}"#)
        sender.respond("GET /workouts/prs", json: #"{"records":[{"id":"p1","sessionId":"s1","exerciseName":"Développé couché","type":"weight","value":80},{"id":"p2","sessionId":"old"}]}"#)
        let summary = WorkoutSummaryModel(context: .stub(sender), sessionId: "s1", local: nil)
        await summary.load()
        XCTAssertEqual(summary.name, "Push")
        XCTAssertEqual(summary.records.map(\.id), ["p1"])
        XCTAssertEqual(summary.totals?.completedSets, 1, "l'échauffement ne compte pas")
        XCTAssertEqual(summary.totals?.volumeKg, 640)
        XCTAssertEqual(summary.duration(now: Date()), 3000)
    }

    @MainActor
    func testSessionDetailWaitsForLocalSessionToSync() async throws {
        let model = WorkoutSessionDetailModel(context: .stub(), sessionId: LocalID().rawValue)
        await model.load()
        XCTAssertNotNil(model.session.error)
    }

    // MARK: Catalogue complet et recherche

    @MainActor
    func testCatalogAsksForEverythingAndReplacesAShortOne() async throws {
        let api = RawAPI()
        var short = ExerciseCatalogStore(query: ExerciseQuery(limit: 1_000))
        try short.apply(HTTPResponse(status: 200, headers: ["etag": "\"v1\""], body: Data(catalog.utf8)))
        api.responses = [HTTPResponse(status: 200, body: Data(#"{"exercises":[{"id":"t","name":"Traction"}]}"#.utf8))]
        let model = ExerciseCatalogModel(context: FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache()), writer: RecordingWriter()),
                                         persistence: MemoryExerciseCatalogPersistence(short))
        XCTAssertEqual(model.exercises.count, 3, "l'ancien catalogue reste affiché")
        XCTAssertTrue(model.needsDownload)
        await model.refresh()
        XCTAssertEqual(api.sent.last?.query["limit"], "2000")
        XCTAssertNil(api.sent.last?.headers["If-None-Match"], "un 304 garderait la liste coupée")
        XCTAssertEqual(model.exercises.map(\.id), ["t"])
        XCTAssertFalse(model.needsDownload)
    }

    func testSearchFindsPullUpsHoweverTheyAreTyped() {
        let exercises = [
            Exercise(id: "dips", name: "Dips pectoraux (dips-traction cage)"),
            Exercise(id: "large", name: "Traction prise large"),
            Exercise(id: "pull_up", key: "pull_up", name: "Traction"),
            Exercise(id: "band", name: "Tractions à l'élastique"),
            Exercise(id: "lateral", name: "Élévations latérales"),
            Exercise(id: "squat", name: "Squat"),
        ]
        func find(_ text: String) -> [String] {
            ExerciseSearch.rank(exercises, query: ExerciseSearch.Query(text), prepared: { ExerciseSearch.Entry($0) }).map(\.id)
        }
        for text in ["traction", "Tractions", "pull ups", "pullup", "tration"] {
            XCTAssertEqual(Set(find(text)), ["dips", "large", "pull_up", "band"], text)
        }
        XCTAssertEqual(find("tractions").first, "pull_up", "le nom exact d'abord")
        XCTAssertEqual(find("traction").last, "dips")
        XCTAssertEqual(find("tractions large"), ["large"])
        XCTAssertEqual(find("elevation laterale"), ["lateral"])
        XCTAssertEqual(find("lats"), [], "« lats » n'est pas « lateral »")
        XCTAssertEqual(find("zzz"), [])
        XCTAssertEqual(find("  "), [])
    }

    // MARK: Listes à faire défiler

    func testUsageCountsEachSessionOnce() {
        let usage = ExerciseUsage(sessions: [["a", "b", "a"], ["b", "c"], ["b", "a"]])
        XCTAssertEqual(usage.recent, ["a", "b", "c"])
        XCTAssertEqual(usage.counts, ["a": 2, "b": 3, "c": 1])
        XCTAssertEqual(usage.sorted(by: .recent), ["a", "b", "c"])
        XCTAssertEqual(usage.sorted(by: .frequent), ["b", "a", "c"])
        XCTAssertEqual(usage.sorted(by: .recent, picked: ["c"]), ["c", "a", "b"])
        XCTAssertEqual(usage.sorted(by: .frequent, picked: ["c"]), ["b", "c", "a"], "à égalité, celui qu'on vient de choisir")
    }

    @MainActor
    func testCatalogListsMineBasicsThenAll() async throws {
        let api = FakeAPI()
        api.on(.get, "/workouts/exercises", .success(#"{"exercises":[{"id":"1","key":"gv-0025","name":"Développé couché","category":"strength"},{"id":"2","key":"pull_up","name":"Traction","category":"strength"},{"id":"3","key":"treadmill","name":"Tapis de course","category":"cardio"},{"id":"4","key":"rare","name":"Zercher","category":"strength"}]}"#))
        api.on(.get, "/workouts/sessions", .success(#"{"sessions":[{"id":"s2","exercises":[{"id":"x","exerciseId":"4","orderIndex":1},{"id":"y","exerciseId":"2","orderIndex":0},{"id":"z","exerciseId":null}]},{"id":"s1","exercises":[{"id":"w","exerciseId":"2"},{"id":"v","exerciseId":"disparu"}]}]}"#))
        // Le mois en cours a des séances ; après six mois vides, on arrête de remonter.
        for _ in 0..<6 { api.on(.get, "/workouts/sessions", .success(#"{"sessions":[]}"#)) }
        api.on(.get, "/workouts/sessions", .failure(APIError(kind: .transport)))
        let context = makeContext(api: api)
        let model = ExerciseCatalogModel(context: context, persistence: MemoryExerciseCatalogPersistence())
        await model.refresh()
        XCTAssertEqual(model.lists.map(\.kind), [.basics(.chest), .basics(.back), .basics(.cardio), .all], "sans séance, pas de « Mes exercices »")

        await model.loadUsage()
        XCTAssertEqual(model.lists.map(\.kind), [.mine, .basics(.chest), .basics(.back), .basics(.cardio), .all])
        XCTAssertEqual(model.lists[0].exercises.map(\.id), ["2", "4"], "dans l'ordre de la séance, sans l'exercice disparu")
        XCTAssertEqual(model.lists.last?.exercises.count, 4)
        let request = try XCTUnwrap(api.requests.last)
        XCTAssertEqual(request.query["view"], "full")
        XCTAssertEqual(request.query["status"], "completed")
        XCTAssertEqual(api.requests.filter { $0.path == "/workouts/sessions" }.count, 7)

        // Rouvrir tout de suite ne redemande rien ; un exercice choisi rejoint la liste.
        let sent = api.requests.count
        await model.loadUsage()
        XCTAssertEqual(api.requests.count, sent)
        model.markPicked(try XCTUnwrap(model.exercise(id: "3")))
        XCTAssertEqual(model.lists[0].exercises.map(\.id), ["3", "2", "4"])
        model.habitSort = .frequent
        XCTAssertEqual(model.lists[0].exercises.map(\.id), ["2", "3", "4"])

        // Les filtres valent pour toutes les listes, la recherche n'en montre qu'une.
        model.category = .cardio
        XCTAssertEqual(model.lists.map(\.kind), [.mine, .basics(.cardio), .all])
        model.category = nil
        model.searchText = "traction"
        XCTAssertEqual(model.lists.map(\.kind), [.results])
        model.searchText = "zzzzzz"
        XCTAssertTrue(model.lists.isEmpty)

        // Hors ligne : les habitudes gardées restent là.
        let offline = ExerciseCatalogModel(context: context, persistence: MemoryExerciseCatalogPersistence())
        await offline.loadUsage()
        XCTAssertEqual(offline.usage.recent, ["2", "4", "disparu"])
    }

    func testUsageMonthsFollowEachOtherWithoutGaps() throws {
        let today = try XCTUnwrap(DayKey("2026-03-15"))
        let months = ExerciseUsageMonth.all(today: today, startOfDay: { _ in Date(timeIntervalSince1970: 0) })
        XCTAssertEqual(months.count, 24)
        XCTAssertEqual(months.prefix(4).map { $0.query.from?.rawValue }, ["2026-03-01", "2026-02-01", "2026-01-01", "2025-12-01"])
        XCTAssertEqual(months.prefix(4).map { $0.query.to?.rawValue }, ["2026-03-31", "2026-02-28", "2026-01-31", "2025-12-31"])
    }

    func testSearchPutsUsualExercisesFirstOnATie() {
        let exercises = [Exercise(id: "a", name: "Curl assis"), Exercise(id: "b", name: "Curl debout")]
        let ranked = ExerciseSearch.rank(exercises, query: ExerciseSearch.Query("curl"), uses: { $0.id == "b" ? 3 : 0 },
                                         prepared: { ExerciseSearch.Entry($0) })
        XCTAssertEqual(ranked.map(\.id), ["b", "a"])
    }
}
