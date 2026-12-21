import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FadioCore

final class APIClientTests: XCTestCase {
    private struct Me: Decodable, Equatable { let id: String }

    func testAddsBearerTokenAndBuildsURLWithSortedQuery() async throws {
        let transport = ScriptedTransport([.respond(json(200, #"{"id":"u1"}"#))])
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: StubTokens(current: "tok"))

        let me: Me = try await client.send(.get("/entries", query: ["to": "2026-12-16", "from": "2026-12-01"]))

        XCTAssertEqual(me, Me(id: "u1"))
        let sent = try XCTUnwrap(transport.sentRequests.first)
        XCTAssertEqual(sent.url?.absoluteString, "https://api.example.test/api/v2/entries?from=2026-12-01&to=2026-12-16")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertEqual(sent.httpMethod, "GET")
        XCTAssertNil(sent.value(forHTTPHeaderField: "Idempotency-Key"))
    }

    func testWritesCarryIdempotencyKeyAndJSONBody() async throws {
        struct Body: Encodable { let water: Double }
        let transport = ScriptedTransport([.respond(json(200, "{}"))])
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: StubTokens(current: "tok"))

        let request = try APIRequest.write(.post, "/quick-entry/log", json: Body(water: 0.25), idempotencyKey: "key-1")
        _ = try await client.send(request)

        let sent = try XCTUnwrap(transport.sentRequests.first)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Idempotency-Key"), "key-1")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(sent.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"water":0.25}"#)
    }

    func testRefreshesOnceOn401ThenReplays() async throws {
        let transport = ScriptedTransport([.respond(json(401, #"{"error":"unauthorized"}"#)), .respond(json(200, #"{"id":"u1"}"#))])
        let tokens = StubTokens(current: "old", refreshed: "new")
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: tokens)

        let me: Me = try await client.send(.get("/users/me"))

        XCTAssertEqual(me.id, "u1")
        XCTAssertEqual(tokens.refreshes, 1)
        XCTAssertEqual(transport.sentRequests.map { $0.value(forHTTPHeaderField: "Authorization") }, ["Bearer old", "Bearer new"])
    }

    func testSecond401IsUnauthorizedWithoutLooping() async {
        let transport = ScriptedTransport([.respond(json(401, "{}")), .respond(json(401, #"{"error":"unauthorized","requestId":"r9"}"#))])
        let tokens = StubTokens(current: "old", refreshed: "new")
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: tokens)

        await assertAPIError(.unauthorized) { _ = try await client.send(.get("/users/me")) }
        XCTAssertEqual(tokens.refreshes, 1)
        XCTAssertEqual(transport.sentRequests.count, 2)
    }

    func testManagementOriginIsScopedToMCPWrites() throws {
        let client = APIClient(baseURL: testBaseURL, tokens: StubTokens(current: "token"))
        let mutation = try Endpoints.revokeChatGPTConnection(connectionId: "id")
        let sent = try client.urlRequest(for: mutation, token: "token")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Origin"), "https://api.example.test")
        let read = try client.urlRequest(for: Endpoints.chatGPTConnections(), token: "token")
        XCTAssertNil(read.value(forHTTPHeaderField: "Origin"))
    }

    func testPublicReportWithoutSessionOrReplay() async throws {
        let transport = ScriptedTransport([.respond(json(200, "{}")), .respond(json(401, "{}"))])
        let tokens = StubTokens(current: nil, refreshed: "new")
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: tokens)
        let request = try Endpoints.reportClientError(.init(message: "test"))
        _ = try await client.send(request)
        await assertAPIError(.unauthorized) { _ = try await client.send(request) }
        XCTAssertEqual(tokens.refreshes, 0)
        XCTAssertEqual(transport.sentRequests.count, 2)
        for sent in transport.sentRequests {
            XCTAssertNil(sent.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(sent.value(forHTTPHeaderField: "Idempotency-Key"))
        }
        let queue = try OfflineQueue(store: MemoryQueueStore(), sender: client)
        await assertAPIError(.validation) { _ = try await queue.enqueue(request) }
        let pending = await queue.pending
        XCTAssertTrue(pending.isEmpty)
    }

    func testNoSessionFailsWithoutCallingTheNetwork() async {
        let transport = ScriptedTransport([])
        let client = APIClient(baseURL: testBaseURL, transport: transport, tokens: StubTokens(current: nil))
        await assertAPIError(.notSignedIn) { _ = try await client.send(.get("/users/me")) }
        XCTAssertTrue(transport.sentRequests.isEmpty)
    }

    func testValidationErrorKeepsFieldErrorsAndRequestId() async {
        let body = #"{"error":"validation-error","fieldErrors":[{"field":"stepGoal","reason":"out-of-range","value":999999,"expected":"0..100000"}],"requestId":"4f1c"}"#
        let client = APIClient(baseURL: testBaseURL, transport: ScriptedTransport([.respond(json(400, body))]), tokens: StubTokens(current: "t"))
        await assertAPIError(.validation) { error in
            XCTAssertEqual(error.requestId, "4f1c")
            XCTAssertEqual(error.payload?.errors(for: "stepGoal").first?.reason, "out-of-range")
            XCTAssertFalse(error.isTemporary)
        } run: { _ = try await client.send(.get("/settings")) }
    }

    func testRateLimitReadsRetryAfter() async {
        let client = APIClient(baseURL: testBaseURL, transport: ScriptedTransport([.respond(json(429, "{}", headers: ["Retry-After": "12"]))]), tokens: StubTokens(current: "t"))
        await assertAPIError(.rateLimited) { error in
            XCTAssertEqual(error.retryAfter, 12)
            XCTAssertTrue(error.isTemporary)
        } run: { _ = try await client.send(.get("/nutrition/foods/search")) }
    }

    func testStatusMapping() async {
        let cases: [(Int, APIError.Kind)] = [(403, .forbidden), (404, .notFound), (409, .conflict), (503, .server), (418, .unexpectedStatus)]
        for (status, kind) in cases {
            let client = APIClient(baseURL: testBaseURL, transport: ScriptedTransport([.respond(json(status, "not json"))]), tokens: StubTokens(current: "t"))
            await assertAPIError(kind) { _ = try await client.send(.get("/x")) }
        }
    }

    func testTransportFailureIsTemporary() async {
        let client = APIClient(baseURL: testBaseURL, transport: ScriptedTransport([.fail(URLError(.notConnectedToInternet))]), tokens: StubTokens(current: "t"))
        await assertAPIError(.transport) { error in XCTAssertTrue(error.isTemporary) } run: {
            _ = try await client.send(.get("/x"))
        }
    }

    func testUnexpectedShapeIsDecodingError() async {
        let client = APIClient(baseURL: testBaseURL, transport: ScriptedTransport([.respond(json(200, #"{"nope":1}"#))]), tokens: StubTokens(current: "t"))
        await assertAPIError(.decoding) { let _: Me = try await client.send(.get("/users/me")) }
    }

    func testRequestRoundTripsThroughCodable() throws {
        let request = try APIRequest.write(.patch, "/entries/2026-12-16", json: ["steps": 12000], idempotencyKey: "k")
        let back = try JSONDecoder().decode(APIRequest.self, from: JSONEncoder().encode(request))
        XCTAssertEqual(back, request)
    }
}

func assertAPIError(
    _ kind: APIError.Kind,
    _ check: (APIError) -> Void = { _ in },
    run: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await run()
        XCTFail("Une erreur \(kind) était attendue", file: file, line: line)
    } catch let error as APIError {
        XCTAssertEqual(error.kind, kind, file: file, line: line)
        check(error)
    } catch {
        XCTFail("Erreur inattendue : \(error)", file: file, line: line)
    }
}

func assertAPIError(_ kind: APIError.Kind, file: StaticString = #filePath, line: UInt = #line, run: () async throws -> Void) async {
    await assertAPIError(kind, { _ in }, run: run, file: file, line: line)
}
