import XCTest
@testable import FadioCore

final class DayKeyTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!
    private let utc = TimeZone(identifier: "UTC")!

    func testLateEveningUTCIsNextDayInParis() throws {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-16T23:30:00Z"))
        XCTAssertEqual(DayKey(date: instant, timeZone: utc).rawValue, "2026-12-16")
        XCTAssertEqual(DayKey(date: instant, timeZone: paris).rawValue, "2026-12-17")
    }

    func testParsesValidDays() {
        XCTAssertEqual(DayKey("2026-12-16")?.rawValue, "2026-12-16")
        XCTAssertEqual(DayKey("2028-02-29")?.rawValue, "2028-02-29")
    }

    func testRejectsImpossibleOrMalformedDays() {
        for raw in ["2026-02-29", "2026-13-01", "2026-04-31", "2026-1-01", "26-12-16", "2026-12-16T00:00", "", "today"] {
            XCTAssertNil(DayKey(raw), raw)
        }
    }

    func testAddingDaysCrossesMonthAndYear() {
        XCTAssertEqual(DayKey("2026-12-31")!.adding(days: 1).rawValue, "2027-01-01")
        XCTAssertEqual(DayKey("2026-03-01")!.adding(days: -1).rawValue, "2026-02-28")
    }

    func testOrdering() {
        XCTAssertLessThan(DayKey("2026-12-16")!, DayKey("2026-12-17")!)
        XCTAssertLessThan(DayKey("2026-11-30")!, DayKey("2026-12-01")!)
    }

    func testCodableRoundTripAsPlainString() throws {
        let data = try JSONEncoder().encode(["date": DayKey("2026-12-16")!])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"date":"2026-12-16"}"#)
        let back = try JSONDecoder().decode([String: DayKey].self, from: data)
        XCTAssertEqual(back["date"], DayKey("2026-12-16"))
        XCTAssertThrowsError(try JSONDecoder().decode([String: DayKey].self, from: Data(#"{"date":"2026-02-30"}"#.utf8)))
    }
}
