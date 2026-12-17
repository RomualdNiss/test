import XCTest
@testable import FadioCore

final class ChatGPTTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testDraftRoute() {
        let request = Endpoints.chatGPTDraft(id: "d1")
        XCTAssertEqual(request.method, .get)
        XCTAssertEqual(request.path, "/mcp/drafts")
        XCTAssertEqual(request.query, ["id": "d1"])
    }

    func testDraftBareOrWrapped() throws {
        let json = #"{"id":"d1","kind":"workout","fingerprint":"sha256abc","payload":{"name":"Push","exercises":[]},"expectedUserId":"u1","createdAt":"2026-12-16T18:30:00.000Z"}"#
        let bare = try decode(ChatGPTDraft.self, json)
        XCTAssertEqual(bare.kindValue, .workout)
        XCTAssertEqual(bare.fingerprint, "sha256abc")
        XCTAssertEqual(bare.payload, .object(["name": .string("Push"), "exercises": .array([])]))
        XCTAssertEqual(try decode(ChatGPTDraft.self, #"{"draft":"# + json + "}"), bare)
        XCTAssertNil(try decode(ChatGPTDraft.self, #"{"id":"d2","kind":"meal"}"#).kindValue)
        XCTAssertThrowsError(try decode(ChatGPTDraft.self, #"{}"#))
    }

    func testDraftOwnership() throws {
        let row = try decode(ChatGPTDraft.self, #"{"draft":{"id":"d1","user_id":"abc","expires_at":"2026-12-19"}}"#)
        XCTAssertTrue(row.belongs(to: "ABC"))
        XCTAssertFalse(row.belongs(to: "other"))
        XCTAssertEqual(row.expiresAt, "2026-12-19")
        let draft = try decode(ChatGPTDraft.self, #"{"id":"d1","expectedUserId":"u1"}"#)
        XCTAssertTrue(draft.belongs(to: "u1"))
        XCTAssertFalse(draft.belongs(to: "u2"))
        XCTAssertFalse(draft.belongs(to: nil))
        XCTAssertTrue(try decode(ChatGPTDraft.self, #"{"id":"d1"}"#).belongs(to: "anyone"))
    }

    func testApproveFromDocumentation() throws {
        let decision = ChatGPTDraftDecision(id: "uuid", fingerprint: "sha256…", approved: true, expectedUserId: "uuid")
        let request = try Endpoints.decideChatGPTDraft(decision)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/mcp/drafts")
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(body(request), #"{"approved":true,"expectedUserId":"uuid","fingerprint":"sha256…","id":"uuid"}"#)
    }

    func testDecisionFromDraftNeedsFingerprint() throws {
        let draft = try decode(ChatGPTDraft.self, #"{"id":"d1","fingerprint":"f","expectedUserId":"u1"}"#)
        XCTAssertEqual(ChatGPTDraftDecision(draft: draft, approved: false),
                       ChatGPTDraftDecision(id: "d1", fingerprint: "f", approved: false, expectedUserId: "u1"))
        XCTAssertNil(ChatGPTDraftDecision(draft: try decode(ChatGPTDraft.self, #"{"id":"d1"}"#), approved: true))
    }

    func testConnectionRoutes() throws {
        XCTAssertEqual(Endpoints.chatGPTConnections(), .get("/mcp/connections"))
        let patch = try Endpoints.removeChatGPTWriteAccess(connectionId: "uuid")
        XCTAssertEqual(patch.method, .patch)
        XCTAssertEqual(patch.path, "/mcp/connections")
        XCTAssertEqual(body(patch), #"{"id":"uuid"}"#)
        let delete = try Endpoints.revokeChatGPTConnection(connectionId: "uuid")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/mcp/connections")
        XCTAssertEqual(body(delete), #"{"id":"uuid"}"#)
    }

    func testConnectionsDecoding() throws {
        let list = try decode(LooseList<ChatGPTConnection>.self, #"{"connections":[{"id":"c1","clientName":"ChatGPT","scope":"read write","createdAt":"2026-12-01T00:00:00Z"},{"id":"c2","scopes":["read"]},{"id":"c3","canWrite":true}]}"#)
        XCTAssertEqual(list.items.map(\.id), ["c1", "c2", "c3"])
        XCTAssertEqual(list.items[0].scopes, ["read", "write"])
        XCTAssertEqual(list.items[0].canWrite, true)
        XCTAssertEqual(list.items[1].canWrite, false)
        XCTAssertEqual(list.items[2].canWrite, true)
        XCTAssertEqual(try decode(LooseList<ChatGPTConnection>.self, #"[]"#).items, [])
    }
}
