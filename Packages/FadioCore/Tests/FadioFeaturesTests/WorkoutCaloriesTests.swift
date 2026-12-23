import XCTest
@testable import FadioFeatures

/// Mêmes séries, mêmes kcal que la webapp : les attendus viennent de son code (`scripts/workout-calories-cases.mjs`).
final class WorkoutCaloriesTests: XCTestCase {
    private struct Case: Decodable {
        struct Exercise: Decodable {
            var id: String
            var info: Exercise_?
            var customName: String?
            var restSec: Double?
            var supersetGroup: String?
            var sets: [Set_]
        }
        struct Exercise_: Decodable {
            var key: String?
            var name: String?
            var category: String?
            var equipment: String?
            var defaultUnit: String?
            var primaryMuscles: [String]?
            var secondaryMuscles: [String]?
            var target: String?
            var bodyPart: String?
            var isCompound: Bool?
        }
        struct Set_: Decodable {
            var reps: Int?
            var weightKg: Double?
            var durationSec: Double?
            var distanceKm: Double?
            var avgInclinePct: Double?
            var elevationGainM: Double?
            var avgHr: Double?
            var intensityRpe: Double?
            var loggedAt: String?
        }
        struct Expected: Decodable {
            var kcal: Double?
            var low: Double?
            var high: Double?
            var met: Double?
            var effort: Double?
            var idle: Double?
            var items: [Double]?
            var mets: [Double?]?
            var notes: [String]?
            var spread: Double?
            var density: Double?
            var muscle: Double?
            var rest: String?
            var reason: String?
        }
        struct Muscle: Decodable {
            var group: String
            var sets: Double
            var intensity: Double
        }
        var name: String
        var weightKg: Double
        var durationSec: Double
        var exercises: [Exercise]
        var suggested: String
        var hasCardio: Bool
        var expected: [String: Expected]
        var muscles: [Muscle]

        var input: [CalorieExercise] {
            exercises.map { exercise in
                CalorieExercise(id: exercise.id, customName: exercise.customName, info: exercise.info.map {
                    LiveExerciseInfo(key: $0.key, name: $0.name, category: $0.category, equipment: $0.equipment, defaultUnit: $0.defaultUnit,
                                     primaryMuscles: $0.primaryMuscles ?? [], secondaryMuscles: $0.secondaryMuscles ?? [], target: $0.target,
                                     bodyPart: $0.bodyPart, isCompound: $0.isCompound)
                }, restSec: exercise.restSec, supersetGroup: exercise.supersetGroup, sets: exercise.sets.map {
                    CalorieSet(reps: $0.reps, weightKg: $0.weightKg, durationSec: $0.durationSec, distanceKm: $0.distanceKm,
                               inclinePct: $0.avgInclinePct, elevationGainM: $0.elevationGainM, avgHr: $0.avgHr, rpe: $0.intensityRpe,
                               loggedAt: WorkoutDates.parse($0.loggedAt))
                })
            }
        }
    }

    private func cases() throws -> [Case] {
        try JSONDecoder().decode([Case].self, from: Data(workoutCaloriesReference.utf8))
    }

    func testSameCaloriesAsTheWebApp() throws {
        let all = try cases()
        XCTAssertGreaterThan(all.count, 15)
        for item in all {
            for intensity in WorkoutIntensity.allCases {
                let expected = try XCTUnwrap(item.expected[intensity.rawValue])
                let label = "\(item.name), \(intensity.rawValue)"
                switch WorkoutCalories.estimate(item.input, weightKg: item.weightKg, durationSec: item.durationSec, intensity: intensity) {
                case .failure(let gap):
                    let reasons: [WorkoutCalorieGap: String] = [.missingWeight: "missing-weight", .missingDuration: "missing-duration",
                                                                .missingEffort: "missing-effort"]
                    XCTAssertEqual(expected.reason, reasons[gap], label)
                case .success(let value):
                    XCTAssertEqual(value.activeCalories, expected.kcal, label)
                    XCTAssertEqual(value.rangeLow, expected.low, label)
                    XCTAssertEqual(value.rangeHigh, expected.high, label)
                    XCTAssertEqual(value.met, expected.met ?? -1, accuracy: 0.0001, label)
                    XCTAssertEqual(value.effortSec, expected.effort, label)
                    XCTAssertEqual(value.idleSec, expected.idle, label)
                    XCTAssertEqual(value.items.map(\.kcal), expected.items, label)
                    XCTAssertEqual(value.items.map { $0.met ?? -1 }, expected.mets?.map { $0 ?? -1 }, label)
                    XCTAssertEqual(value.breakdown.notes, expected.notes, label)
                    XCTAssertEqual(value.breakdown.spread, expected.spread ?? -1, accuracy: 0.0001, label)
                    XCTAssertEqual(value.breakdown.densityFactor, expected.density ?? -1, accuracy: 0.0001, label)
                    XCTAssertEqual(value.breakdown.muscleFactor, expected.muscle ?? -1, accuracy: 0.0001, label)
                    XCTAssertEqual(value.breakdown.restSource, expected.rest, label)
                }
            }
            XCTAssertEqual(WorkoutCalories.suggestedIntensity(item.input).rawValue, item.suggested, item.name)
            XCTAssertEqual(WorkoutCalories.hasCardio(item.input), item.hasCardio, item.name)
        }
    }

    func testSameMusclesAsTheWebApp() throws {
        for item in try cases() {
            let shares = MuscleFocus.shares(item.input.map {
                .init(sets: $0.sets.count, primary: $0.info?.primaryMuscles ?? [], secondary: $0.info?.secondaryMuscles ?? [])
            })
            XCTAssertEqual(shares.map(\.group.rawValue), item.muscles.map(\.group), item.name)
            XCTAssertEqual(shares.map(\.sets), item.muscles.map(\.sets), item.name)
            for (mine, theirs) in zip(shares, item.muscles) {
                XCTAssertEqual(mine.intensity, theirs.intensity, accuracy: 0.0001, item.name)
            }
        }
    }

    func testDetailsKeepTheKeysTheWebAppReads() throws {
        let squat = CalorieExercise(id: "x", info: LiveExerciseInfo(name: "Squat", category: "strength", primaryMuscles: ["quads"]),
                                    sets: [CalorieSet(reps: 5, weightKg: 100)])
        let value = try WorkoutCalories.estimate([squat], weightKg: 80, durationSec: 600, intensity: .high).get()
        let details = try XCTUnwrap(JSONValue.from(value))
        XCTAssertEqual(details["methodVersion"]?.stringValue, "fittrack-met-2025-v7")
        XCTAssertEqual(details["intensity"]?.stringValue, "high")
        XCTAssertNotNil(details["rangeLow"])
        XCTAssertNotNil(details["breakdown"]?["restSec"])
        guard case .object(let map) = details, case .array(let items)? = details["items"] else { return XCTFail("détail illisible") }
        XCTAssertLessThanOrEqual(map.count, 40, "le serveur refuse au-delà")
        XCTAssertEqual(items.first?["exerciseId"]?.stringValue, "x")
        XCTAssertEqual(items.first?["sets"]?["reps"]?.numberValue, 5)
    }

    func testLegsSpreadOverThreeGroupsAndCardioColorsNothing() {
        let shares = MuscleFocus.shares([.init(sets: 3, primary: ["legs"], secondary: []), .init(sets: 1, primary: ["cardio"], secondary: ["Upper Back"])])
        XCTAssertEqual(shares.map(\.group), [.glutes, .hamstrings, .quads, .back])
        XCTAssertEqual(shares.map(\.sets), [1, 1, 1, 0.5])
    }
}
