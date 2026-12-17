import XCTest
@testable import FadioCore

final class InsightsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    func testListRoute() {
        let request = Endpoints.insights(periodType: .weekly, periodStart: DayKey("2026-12-07"), limit: 4)
        XCTAssertEqual(request.method, .get)
        XCTAssertEqual(request.path, "/insights")
        XCTAssertEqual(request.query, ["periodType": "weekly", "periodStart": "2026-12-07", "limit": "4"])
        XCTAssertEqual(Endpoints.insights().query, [:])
    }

    func testGenerateFromDocumentation() throws {
        let request = try Endpoints.generateInsight(periodType: .weekly, periodStart: DayKey("2026-12-07")!)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/insights/generate")
        XCTAssertNotNil(request.idempotencyKey)
        XCTAssertEqual(String(decoding: request.body ?? Data(), as: UTF8.self), #"{"periodStart":"2026-12-07","periodType":"weekly"}"#)
    }

    func testInsightWithNarrative() throws {
        let insight = try decode(Insight.self, #"{"id":"i1","periodType":"weekly","periodStart":"2026-12-07","summary":"Belle semaine.","highlights":["4 séances"],"metrics":{"workouts":4},"createdAt":"2026-12-14T08:00:00Z"}"#)
        XCTAssertEqual(insight.periodTypeValue, .weekly)
        XCTAssertEqual(insight.text, "Belle semaine.")
        XCTAssertTrue(insight.hasNarrative)
        XCTAssertEqual(insight.highlights, ["4 séances"])
        XCTAssertEqual(insight.metrics, .object(["workouts": .number(4)]))
        XCTAssertEqual(insight.generatedAt, "2026-12-14T08:00:00Z")
    }

    func testInsightWithoutNarrativeOrId() throws {
        let insight = try decode(Insight.self, #"{"periodType":"monthly","periodStart":"2026-11-01","stats":{"kcal":2100}}"#)
        XCTAssertEqual(insight.id, "monthly:2026-11-01")
        XCTAssertFalse(insight.hasNarrative)
        XCTAssertNotNil(insight.metrics)
        XCTAssertNil(try decode(Insight.self, #"{"periodType":"yearly"}"#).periodTypeValue)
    }

    func testListEnvelopes() throws {
        XCTAssertEqual(try decode(LooseList<Insight>.self, #"{"insights":[{"id":"a"}]}"#).items.map(\.id), ["a"])
        XCTAssertEqual(try decode(LooseList<Insight>.self, #"[]"#).items, [])
    }

    func testGeneratedInsightShapes() throws {
        XCTAssertEqual(try decode(GeneratedInsight.self, #"{"ok":true,"insight":{"id":"i9","text":"Ok"}}"#).insight?.id, "i9")
        XCTAssertEqual(try decode(GeneratedInsight.self, #"{"id":"i8","periodStart":"2026-12-07"}"#).insight?.id, "i8")
        XCTAssertNil(try decode(GeneratedInsight.self, #"{"ok":true}"#).insight)
    }
}
