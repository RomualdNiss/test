import XCTest
@testable import FadioCore

/// Un faux client : il rend des réponses par ordre d'arrivée et garde ce qu'il a reçu.
final class ScriptedSender: APISending, @unchecked Sendable {
    enum Step {
        case ok(String)
        case fail(APIError)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var received: [APIRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    func send(_ request: APIRequest) async throws -> HTTPResponse {
        let step: Step = lock.withLock {
            received.append(request)
            precondition(!steps.isEmpty, "Envoi inattendu : \(request.path)")
            return steps.removeFirst()
        }
        switch step {
        case .ok(let body): return HTTPResponse(status: 200, body: Data(body.utf8))
        case .fail(let error): throw error
        }
    }

    var requests: [APIRequest] { lock.withLock { received } }

    func push(_ more: [Step]) { lock.withLock { steps.append(contentsOf: more) } }
}

final class OfflineQueueTests: XCTestCase {
    private func water(_ liters: Double) throws -> APIRequest {
        try APIRequest.write(.post, "/quick-entry/log", json: ["type": "hydration", "water": "\(liters)"])
    }

    func testNestedWorkoutIDsUseResolvedParentAndExplicitIndex() throws {
        func created(_ path: String, _ input: [String: Int], _ pointer: String, _ json: String) throws -> String? {
            let request = try APIRequest.write(.post, path, json: input)
            return OfflineQueue.createdID(pointer, request: request, response: Data(json.utf8))?.value
        }
        let routine = #"{"routine":{"days":[{"id":"d2","dayIndex":2,"exercises":[{"id":"re","orderIndex":0}]},{"id":"d1","dayIndex":1}]}}"#
        XCTAssertEqual(try created("/workouts/routines/r/days", ["dayIndex":2], "/day/id", routine), "d2")
        XCTAssertEqual(try created("/workouts/routines/days/d2/exercises", ["orderIndex":0], "/exercise/id", routine), "re")
        let session = #"{"session":{"exercises":[{"id":"a","orderIndex":1,"sets":[{"id":42,"setIndex":1}]},{"id":"b","orderIndex":0,"sets":[{"id":8,"setIndex":1}]}]}}"#
        XCTAssertEqual(try created("/workouts/sessions/s/exercises", ["orderIndex":1], "/exercise/id", session), "a")
        XCTAssertEqual(try created("/workouts/exercises/a/sets", ["setIndex":1], "/set/id", session), "42")
        XCTAssertNil(try created("/workouts/exercises/c/sets", ["setIndex":1], "/set/id", session))
        XCTAssertEqual(try created("/nutrition/meals/m/items", [:], Endpoints.createdMealItemIDPointer, #"{"meal":{},"itemId":12}"#), "12")
    }

    func testDrainsInOrderWithStableIdempotencyKeys() async throws {
        let sender = ScriptedSender([.ok("{}"), .ok("{}")])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        let first = try await queue.enqueue(try water(0.25), label: "250 ml")
        let second = try await queue.enqueue(try water(0.5))

        let outcome = await queue.flush()

        XCTAssertEqual(outcome, .drained)
        XCTAssertEqual(sender.requests.map(\.idempotencyKey), [first.id.uuidString, second.id.uuidString])
        let pending = await queue.pending
        XCTAssertTrue(pending.isEmpty)
    }

    func testOfflineStopsAndResumesWithTheSameKey() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .transport))])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        let write = try await queue.enqueue(try water(0.25))
        try await queue.enqueue(try water(0.5))

        let offline = await queue.flush()
        XCTAssertEqual(offline, .offline)
        let afterOffline = await queue.pending
        XCTAssertEqual(afterOffline.count, 2)
        XCTAssertEqual(afterOffline.first?.attempts, 1)

        sender.push([.ok("{}"), .ok("{}")])
        let back = await queue.flush()
        XCTAssertEqual(back, .drained)
        XCTAssertEqual(sender.requests.map(\.idempotencyKey).prefix(2), [write.id.uuidString, write.id.uuidString])
    }

    func testSurvivesAppRestartThroughTheFileStore() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-queue-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let first = try OfflineQueue(store: FileQueueStore(url: url), sender: ScriptedSender([]))
        let write = try await first.enqueue(try water(0.25), label: "250 ml")

        let sender = ScriptedSender([.ok("{}")])
        let reopened = try OfflineQueue(store: FileQueueStore(url: url), sender: sender)
        let pending = await reopened.pending
        XCTAssertEqual(pending, [write])
        let outcome = await reopened.flush()
        XCTAssertEqual(outcome, .drained)
        XCTAssertEqual(sender.requests.first?.idempotencyKey, write.id.uuidString)
    }

    func testLocalIDIsReplacedInPathAndBody() async throws {
        let sender = ScriptedSender([.ok(#"{"meal":{"id":"srv-meal"}}"#), .ok(#"{"entry":{"id":812}}"#), .ok("{}")])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        let meal = LocalID()
        let entry = LocalID()

        try await queue.enqueue(try .write(.post, "/nutrition/meals", json: ["name": "Déjeuner"]),
                                produces: .init(localID: meal, jsonPointer: "/meal/id"))
        try await queue.enqueue(try .write(.post, "/x", json: ["k": "v"]),
                                produces: .init(localID: entry, jsonPointer: "/entry/id"))
        try await queue.enqueue(try .write(.post, "/nutrition/meals/\(meal)/items", json: ["mealId": meal.rawValue, "entryId": entry.rawValue]))

        let outcome = await queue.flush()

        XCTAssertEqual(outcome, .drained)
        let last = try XCTUnwrap(sender.requests.last)
        XCTAssertEqual(last.path, "/nutrition/meals/srv-meal/items")
        XCTAssertEqual(String(decoding: try XCTUnwrap(last.body), as: UTF8.self), #"{"entryId":812,"mealId":"srv-meal"}"#)
        let resolved = await queue.serverID(for: meal)
        XCTAssertEqual(resolved, "srv-meal")
    }

    func testRejectedCreateTakesItsDependentsAlongButNotOthers() async throws {
        let rejected = APIError(kind: .validation, status: 400, payload: try JSONDecoder().decode(
            APIErrorPayload.self, from: Data(#"{"error":"validation-error","code":"BAD","requestId":"r1"}"#.utf8)))
        let sender = ScriptedSender([.fail(rejected), .ok("{}")])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        let meal = LocalID()

        try await queue.enqueue(try .write(.post, "/nutrition/meals", json: ["name": ""]),
                                produces: .init(localID: meal, jsonPointer: "/meal/id"))
        try await queue.enqueue(try .write(.post, "/nutrition/meals/\(meal)/items", json: ["grams": 150]))
        try await queue.enqueue(try water(0.25))

        let outcome = await queue.flush()

        XCTAssertEqual(outcome, .drained)
        XCTAssertEqual(sender.requests.map(\.path), ["/nutrition/meals", "/quick-entry/log"])
        let failed = await queue.failed
        XCTAssertEqual(failed.map(\.reason), [.rejected, .dependencyFailed])
        XCTAssertEqual(failed.first?.code, "BAD")
        XCTAssertEqual(failed.first?.requestId, "r1")
    }

    func testConflictIsSetAsideAndQueueContinues() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .conflict, status: 409)), .ok("{}")])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        try await queue.enqueue(try .write(.patch, "/entries/2026-12-16", json: ["steps": 12000]))
        try await queue.enqueue(try water(0.25))

        let outcome = await queue.flush()
        let failed = await queue.failed
        XCTAssertEqual(outcome, .drained)
        XCTAssertEqual(failed.map(\.reason), [.conflict])
    }

    func testRateLimitAndServerErrorsStopTheQueue() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .rateLimited, status: 429, retryAfter: 30)), .fail(APIError(kind: .server, status: 503))])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        try await queue.enqueue(try water(0.25))

        let limited = await queue.flush()
        XCTAssertEqual(limited, .rateLimited(retryAfter: 30))
        let down = await queue.flush()
        XCTAssertEqual(down, .serverUnavailable)
        let pending = await queue.pending
        XCTAssertEqual(pending.first?.attempts, 2)
    }

    func testSignedOutKeepsEverything() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .notSignedIn))])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        try await queue.enqueue(try water(0.25))

        let outcome = await queue.flush()
        let pending = await queue.pending
        XCTAssertEqual(outcome, .signedOut)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.attempts, 0)
    }

    func testDeletingSomethingAlreadyGoneIsNotAFailure() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .notFound, status: 404)), .fail(APIError(kind: .forbidden, status: 403)),
                                     .fail(APIError(kind: .notFound, status: 404))])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        try await queue.enqueue(.write(.delete, "/workouts/sessions/s1"))
        // Jamais créée sur le serveur : il n'y a rien à supprimer.
        try await queue.enqueue(.write(.delete, "/workouts/sessions/\(LocalID())"))
        let refused = try await queue.enqueue(.write(.delete, "/workouts/sessions/s2"))
        let edit = try await queue.enqueue(try .write(.patch, "/workouts/sessions/s3", json: ["name": "Push"]))

        let outcome = await queue.flush()

        XCTAssertEqual(outcome, .drained)
        let failed = await queue.failed
        XCTAssertEqual(failed.map(\.id), [refused.id, edit.id], "un vrai refus reste visible")
    }

    func testOldAlreadyDoneDeletionsLeaveTheScreenAtLaunch() async throws {
        func failure(_ request: APIRequest, status: Int?) -> FailedWrite {
            FailedWrite(write: PendingWrite(id: UUID(), request: request, createdAt: Date()), reason: status == nil ? .dependencyFailed : .rejected,
                        status: status, failedAt: Date())
        }
        var state = QueueState()
        let kept = failure(.write(.delete, "/workouts/sessions/s1"), status: 403)
        state.failed = [failure(.write(.delete, "/workouts/sessions/s1"), status: 404), failure(.write(.delete, "/workouts/sessions/s2"), status: nil), kept]
        let queue = try OfflineQueue(store: MemoryQueueStore(state), sender: ScriptedSender([]))
        let failed = await queue.failed
        XCTAssertEqual(failed, [kept])
    }

    func testRetryAndDiscardFailed() async throws {
        let sender = ScriptedSender([.fail(APIError(kind: .forbidden, status: 403)), .ok("{}")])
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: sender)
        let write = try await queue.enqueue(try water(0.25))
        _ = await queue.flush()

        await queue.retryFailed(write.id)
        let retried = await queue.flush()
        XCTAssertEqual(retried, .drained)
        XCTAssertEqual(sender.requests.map(\.idempotencyKey), [write.id.uuidString, write.id.uuidString])
        let failed = await queue.failed
        XCTAssertTrue(failed.isEmpty)
    }

    func testFindsLocalIDsInText() {
        let a = LocalID(), b = LocalID()
        XCTAssertEqual(LocalID.occurrences(in: "/x/\(a)/y?z=\(b)"), [a, b])
        XCTAssertTrue(LocalID.occurrences(in: "local-pas-un-uuid").isEmpty)
    }

    func testJSONPointerExtraction() {
        let body = Data(#"{"meal":{"id":"m1","items":[{"id":7}]}}"#.utf8)
        XCTAssertEqual(OfflineQueue.extract("/meal/id", from: body), .init(value: "m1", isNumber: false))
        XCTAssertEqual(OfflineQueue.extract("/meal/items/0/id", from: body), .init(value: "7", isNumber: true))
        XCTAssertNil(OfflineQueue.extract("/meal/missing", from: body))
    }
}
