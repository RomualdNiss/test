import XCTest
@testable import FadioFeatures

/// Un faux transport de l'API pour les tests des écrans : réponses par chemin.
final class FakeAPI: APISending, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: [Result<String, APIError>]] = [:]
    private var log: [APIRequest] = []

    init() {}

    /// Ajoute une réponse pour « MÉTHODE /chemin » (consommées dans l'ordre ; la dernière est répétée).
    func on(_ method: HTTPMethod = .get, _ path: String, _ result: Result<String, APIError>) {
        lock.withLock { responses["\(method.rawValue) \(path)", default: []].append(result) }
    }

    func send(_ request: APIRequest) async throws -> HTTPResponse {
        let result: Result<String, APIError>? = lock.withLock {
            log.append(request)
            let key = "\(request.method.rawValue) \(request.path)"
            guard var list = responses[key], !list.isEmpty else { return nil }
            let first = list.count > 1 ? list.removeFirst() : list[0]
            responses[key] = list
            return first
        }
        switch result {
        case .success(let body): return HTTPResponse(status: 200, body: Data(body.utf8))
        case .failure(let error): throw error
        case nil: throw APIError(kind: .notFound, status: 404, detail: "Pas de réponse prévue pour \(request.method.rawValue) \(request.path)")
        }
    }

    var requests: [APIRequest] { lock.withLock { log } }
}

func makeContext(api: FakeAPI, writer: RecordingWriter = RecordingWriter(), now: Date = Date(timeIntervalSince1970: 1_797_440_000), timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!) -> FadioContext {
    FadioContext(reader: CachingReader(sender: api, cache: MemoryResponseCache(), now: { now }), writer: writer, now: { now }, timeZone: { timeZone })
}

final class InfrastructureTests: XCTestCase {
    private struct Item: Decodable, Equatable { let n: Int }

    func testReaderFallsBackToCacheWhenOffline() async throws {
        let api = FakeAPI()
        let reader = CachingReader(sender: api, cache: MemoryResponseCache())
        api.on(.get, "/x", .success(#"{"n":1}"#))
        api.on(.get, "/x", .failure(APIError(kind: .transport)))

        let first: Fresh<Item> = try await reader.fetch(.get("/x"))
        let second: Fresh<Item> = try await reader.fetch(.get("/x"))

        XCTAssertEqual(first.value, Item(n: 1))
        XCTAssertFalse(first.isStale)
        XCTAssertEqual(second.value, Item(n: 1))
        XCTAssertTrue(second.isStale)
    }

    func testReaderRethrowsWhenNothingCachedOrPermanentError() async {
        let api = FakeAPI()
        let reader = CachingReader(sender: api, cache: MemoryResponseCache())
        api.on(.get, "/x", .failure(APIError(kind: .transport)))
        do {
            let _: Fresh<Item> = try await reader.fetch(.get("/x"))
            XCTFail("attendu : erreur")
        } catch {
            XCTAssertEqual((error as? APIError)?.kind, .transport)
        }
    }

    func testCacheKeyIgnoresQueryOrder() {
        XCTAssertEqual(CachingReader.cacheKey(for: .get("/e", query: ["b": "2", "a": "1"])),
                       CachingReader.cacheKey(for: .get("/e", query: ["a": "1", "b": "2"])))
    }

    func testFileCacheRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-cache-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = FileResponseCache(directory: dir)
        cache.store(Data("abc".utf8), for: "GET /x?", at: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(cache.entry(for: "GET /x?")?.data, Data("abc".utf8))
        cache.removeAll()
        XCTAssertNil(cache.entry(for: "GET /x?"))
    }

    func testLoadKeepsPreviousValueOnFailure() async {
        let api = FakeAPI()
        api.on(.get, "/x", .failure(APIError(kind: .server, status: 503)))
        let reader = CachingReader(sender: api, cache: MemoryResponseCache())
        let state: Loadable<Item> = await reader.load(.get("/x"), previous: .loaded(Item(n: 7), isStale: false))
        XCTAssertEqual(state.value, Item(n: 7))
        XCTAssertEqual(state.error?.kind, .server)
        XCTAssertTrue(state.isStale)
    }

    func testContextDaysAndWeeksFollowTheProfileTimeZone() {
        // 2026-12-16T23:30Z : déjà le jeudi 17 à Paris.
        let ctx = makeContext(api: FakeAPI(), now: ISO8601DateFormatter().date(from: "2026-12-16T23:30:00Z")!)
        XCTAssertEqual(ctx.today.rawValue, "2026-12-17")
        XCTAssertEqual(ctx.hour, 0)
        XCTAssertEqual(ctx.weekStart(containing: DayKey("2026-12-17")!).rawValue, "2026-12-14")
        XCTAssertEqual(ctx.weekStart(containing: DayKey("2026-12-14")!).rawValue, "2026-12-14")
        XCTAssertEqual(ctx.weekStart(containing: DayKey("2026-12-20")!).rawValue, "2026-12-14")
    }

    @MainActor
    func testRouterWorkoutLifecycle() async {
        let router = AppRouter()
        router.present(.nutrition(.recipes))
        router.startWorkout(.empty(name: nil))
        XCTAssertNil(router.sheet)
        XCTAssertEqual(router.expandedWorkout, .empty(name: nil))
        router.minimizeWorkout()
        XCTAssertNil(router.expandedWorkout)
        XCTAssertNotNil(router.liveWorkout)
        router.endWorkout()
        XCTAssertNil(router.liveWorkout)
    }

    func testRecordingWriterKeepsWritesInOrder() async throws {
        let writer = RecordingWriter()
        try await writer.enqueue(.write(.post, "/a"), label: "a")
        try await writer.enqueue(.write(.post, "/b"))
        XCTAssertEqual(writer.writes.map(\.request.path), ["/a", "/b"])
    }
}
