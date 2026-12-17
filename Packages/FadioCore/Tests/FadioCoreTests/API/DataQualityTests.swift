import XCTest
@testable import FadioCore

final class DataQualityTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testIssuesQuery() {
        let request = Endpoints.dataQualityIssues(status: .open, severity: "high", days: 400, refresh: false, limit: 20)
        XCTAssertEqual(request.method, .get)
        XCTAssertEqual(request.path, "/data-quality/issues")
        XCTAssertEqual(request.query, ["status": "open", "severity": "high", "days": "180", "refresh": "false", "limit": "20"])
        XCTAssertEqual(Endpoints.dataQualityIssues().query, [:])
        XCTAssertEqual(Endpoints.dataQualityIssues(days: 0).query["days"], "1")
    }

    func testWritesFromDocumentation() throws {
        let refresh = Endpoints.refreshDataQuality()
        XCTAssertEqual(refresh.method, .post)
        XCTAssertEqual(refresh.path, "/data-quality/refresh")
        XCTAssertNotNil(refresh.idempotencyKey)

        let resolve = try Endpoints.resolveDataQualityIssue(id: "q1", note: "Pesée corrigée")
        XCTAssertEqual(resolve.path, "/data-quality/issues/q1/resolve")
        XCTAssertEqual(body(resolve), #"{"resolutionNote":"Pesée corrigée"}"#)
        XCTAssertEqual(body(try Endpoints.resolveDataQualityIssue(id: "q1")), #"{}"#)

        let snooze = try Endpoints.snoozeDataQualityIssue(id: "q1", until: DayKey("2026-12-23")!)
        XCTAssertEqual(snooze.method, .post)
        XCTAssertEqual(snooze.path, "/data-quality/issues/q1/snooze")
        XCTAssertEqual(body(snooze), #"{"until":"2026-12-23"}"#)
    }

    func testIssueDecoding() throws {
        let list = try decode(LooseList<DataQualityIssue>.self, #"{"issues":[{"id":"q1","kind":"weight_outlier","severity":"high","status":"open","date":"2026-12-10","message":"Pesée aberrante","data":{"weight":180}},{"no":"id"}]}"#)
        XCTAssertEqual(list.items.count, 1)
        let issue = try XCTUnwrap(list.items.first)
        XCTAssertEqual(issue.type, "weight_outlier")
        XCTAssertEqual(issue.statusValue, .open)
        XCTAssertEqual(issue.date, "2026-12-10")
        XCTAssertEqual(issue.details, .object(["weight": .number(180)]))
        XCTAssertNil(try decode(DataQualityIssue.self, #"{"id":1,"status":"archived"}"#).statusValue)
    }
}
