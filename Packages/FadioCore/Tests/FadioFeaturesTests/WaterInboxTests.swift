import XCTest
@testable import FadioFeatures

final class WaterInboxTests: XCTestCase {
    private func inbox() -> WaterInbox {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return WaterInbox(directory: directory)
    }

    func testTapsAreKeptUntilHandedToTheQueue() throws {
        let inbox = inbox()
        let today = DayKey("2026-12-22")!
        XCTAssertEqual(inbox.entries(), [])
        let glass = WaterInbox.Entry(milliliters: 250, day: today)
        let flask = WaterInbox.Entry(milliliters: 750, day: today)
        try inbox.add(glass)
        try inbox.add(flask)
        XCTAssertEqual(inbox.entries(), [glass, flask], "deux taps rapprochés comptent tous les deux")
        XCTAssertEqual(inbox.liters(on: today), 1)
        XCTAssertEqual(inbox.liters(on: today.adding(days: 1)), 0)
        try inbox.remove(glass.id)
        XCTAssertEqual(inbox.entries(), [flask])
        inbox.clear()
        XCTAssertEqual(inbox.entries(), [])
    }

    func testMacroLeft() {
        var snapshot = WidgetSnapshot(day: DayKey("2026-12-22")!, timeZoneID: "Europe/Paris", generatedAt: Date(timeIntervalSince1970: 0))
        XCTAssertNil(WidgetSnapshot.left(snapshot.proteinGrams, of: snapshot.proteinGoalGrams), "sans objectif, rien à dire")
        snapshot.proteinGoalGrams = 130
        XCTAssertEqual(WidgetSnapshot.left(snapshot.proteinGrams, of: snapshot.proteinGoalGrams), 130)
        snapshot.proteinGrams = 142
        XCTAssertEqual(WidgetSnapshot.left(snapshot.proteinGrams, of: snapshot.proteinGoalGrams), -12)
    }
}
