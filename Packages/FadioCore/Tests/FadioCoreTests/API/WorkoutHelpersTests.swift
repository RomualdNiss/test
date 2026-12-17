import XCTest
@testable import FadioCore

final class WorkoutHelpersTests: XCTestCase {
    private struct Item: Equatable {
        let name: String
        let index: Int?
    }

    func testOrderingIsStableWithMissingIndexesLast() {
        let items = [Item(name: "a", index: 2), Item(name: "b", index: nil), Item(name: "c", index: 0),
                     Item(name: "d", index: 2), Item(name: "e", index: nil), Item(name: "f", index: -1)]
        XCTAssertEqual(WorkoutOrdering.sorted(items, by: \.index).map(\.name), ["f", "c", "a", "d", "b", "e"])
        XCTAssertEqual(WorkoutOrdering.sorted([Item](), by: \.index), [])
    }

    func testOrderingKeepsReceivedOrderForEqualKeys() {
        let items = (0..<50).map { Item(name: "\($0)", index: $0 % 3) }
        let sorted = WorkoutOrdering.sorted(items, by: \.index)
        XCTAssertEqual(sorted.filter { $0.index == 1 }.map(\.name), items.filter { $0.index == 1 }.map(\.name))
        XCTAssertEqual(sorted.map(\.index), sorted.map(\.index).sorted { ($0 ?? 0) < ($1 ?? 0) })
    }

    func testTargetFromRanges() {
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: 6, repRangeMax: 10).reps, .range(6, 10))
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: 10, repRangeMax: 6).reps, .range(6, 10), "bornes inversées remises dans l'ordre")
        XCTAssertEqual(SetTarget(sets: 4, repRangeMin: 8, repRangeMax: 8).reps, .exact(8))
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: 12, repRangeMax: nil).reps, .atLeast(12))
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: nil, repRangeMax: 15).reps, .atMost(15))
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: nil, repRangeMax: nil).reps, .none)
        XCTAssertEqual(SetTarget(sets: 3, repRangeMin: -1, repRangeMax: 5).reps, .atMost(5))
    }

    func testTargetSets() {
        XCTAssertEqual(SetTarget(sets: 3, reps: .none).sets, 3)
        XCTAssertNil(SetTarget(sets: 0, reps: .none).sets)
        XCTAssertNil(SetTarget(sets: -2, reps: .exact(5)).sets)
        XCTAssertTrue(SetTarget(sets: nil, repRangeMin: nil, repRangeMax: nil).isEmpty)
        XCTAssertFalse(SetTarget(sets: nil, reps: .exact(5)).isEmpty)
    }

    func testTargetBoundsAndContains() {
        let range = SetTarget(sets: 3, reps: .range(6, 10))
        XCTAssertEqual(range.minimumReps, 6)
        XCTAssertEqual(range.maximumReps, 10)
        XCTAssertFalse(range.contains(reps: 5))
        XCTAssertTrue(range.contains(reps: 6))
        XCTAssertTrue(range.contains(reps: 10))
        XCTAssertFalse(range.contains(reps: 11))

        let exact = SetTarget(sets: 4, reps: .exact(8))
        XCTAssertEqual(exact.minimumReps, 8)
        XCTAssertEqual(exact.maximumReps, 8)
        XCTAssertTrue(exact.contains(reps: 8))
        XCTAssertFalse(exact.contains(reps: 9))

        let atLeast = SetTarget(sets: nil, reps: .atLeast(12))
        XCTAssertEqual(atLeast.minimumReps, 12)
        XCTAssertNil(atLeast.maximumReps)
        XCTAssertTrue(atLeast.contains(reps: 30))

        let atMost = SetTarget(sets: nil, reps: .atMost(5))
        XCTAssertNil(atMost.minimumReps)
        XCTAssertEqual(atMost.maximumReps, 5)
        XCTAssertTrue(atMost.contains(reps: 1))
        XCTAssertFalse(atMost.contains(reps: 6))

        XCTAssertTrue(SetTarget(sets: 3, reps: .none).contains(reps: 100))
    }
}
