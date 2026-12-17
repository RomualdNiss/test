import XCTest
@testable import FadioCore

final class ProgressionAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    // MARK: Routes

    func testRoutes() throws {
        let progression = Endpoints.exerciseProgression("e1", limit: 12)
        XCTAssertEqual(progression.method, .get)
        XCTAssertEqual(progression.path, "/workouts/progression/exercises/e1")
        XCTAssertEqual(progression.query, ["limit": "12"])
        XCTAssertEqual(Endpoints.exerciseProgression("e1").query, [:])

        let prs = Endpoints.personalRecords(exerciseId: "e1", limit: 5)
        XCTAssertEqual(prs.method, .get)
        XCTAssertEqual(prs.path, "/workouts/prs")
        XCTAssertEqual(prs.query, ["exerciseId": "e1", "limit": "5"])
        XCTAssertEqual(Endpoints.personalRecords().query, [:])

        let load = Endpoints.loadSummary(from: try XCTUnwrap(DayKey("2026-12-01")), to: try XCTUnwrap(DayKey("2026-12-14")))
        XCTAssertEqual(load.method, .get)
        XCTAssertEqual(load.path, "/workouts/load-summary")
        XCTAssertEqual(load.query, ["from": "2026-12-01", "to": "2026-12-14"])
    }

    // MARK: Progression

    func testProgressionWithBestSetObject() throws {
        let progression = try decode(ExerciseProgression.self, #"{"exerciseId":"e1","points":[{"sessionId":"s1","date":"2026-12-01","bestSet":{"reps":8,"weightKg":80},"e1rm":101.3,"volume":2400},{"sessionId":"s2","entryDate":"2026-12-08T17:00:00Z","bestSet":{"reps":6,"weightKg":85,"e1rm":102}}]}"#)
        XCTAssertEqual(progression.exerciseId, "e1")
        XCTAssertEqual(progression.points.count, 2)
        XCTAssertEqual(progression.points[0], ProgressionPoint(sessionId: "s1", date: "2026-12-01", bestReps: 8, bestWeightKg: 80, estimatedOneRepMaxKg: 101.3, volumeKg: 2400))
        XCTAssertEqual(progression.points[1].day, DayKey("2026-12-08"))
        XCTAssertEqual(progression.points[1].estimatedOneRepMaxKg, 102)
        XCTAssertEqual(progression.bestEstimatedOneRepMaxKg, 102)
    }

    func testProgressionAlternativeShapes() throws {
        let nested = try decode(ExerciseProgression.self, #"{"progression":{"exercise":{"id":"e2","name":"Squat"},"sessions":[{"date":"2026-12-01","bestReps":"5","bestWeightKg":"120","estimatedOneRepMax":135,"setCount":4},"illisible"]}}"#)
        XCTAssertEqual(nested.exerciseId, "e2")
        XCTAssertEqual(nested.exercise?.name, "Squat")
        XCTAssertEqual(nested.points, [ProgressionPoint(date: "2026-12-01", bestReps: 5, bestWeightKg: 120, estimatedOneRepMaxKg: 135, setCount: 4)])

        let list = try decode(ExerciseProgression.self, #"{"progression":[{"date":"2026-12-02","weightKg":60,"reps":10}]}"#)
        XCTAssertEqual(list.points.map(\.bestWeightKg), [60])

        let bare = try decode(ExerciseProgression.self, #"[{"date":"a"},{"date":"b"}]"#)
        XCTAssertEqual(bare.points.map(\.date), ["a", "b"])
        XCTAssertNil(bare.exerciseId)

        let empty = try decode(ExerciseProgression.self, "{}")
        XCTAssertEqual(empty.points, [])
        XCTAssertNil(empty.bestEstimatedOneRepMaxKg)
    }

    // MARK: Records

    func testRecordsShapes() throws {
        let list = try decode(PersonalRecordList.self, #"{"prs":[{"id":"p1","exerciseId":"e1","exerciseName":"Développé couché","type":"weight","value":100,"reps":1,"weightKg":100,"sessionId":"s1","achievedAt":"2026-12-10T18:00:00Z"},{"exercise":{"id":3,"name":"Squat"},"kind":"e1rm","e1rm":140.5,"date":"2026-12-11"}]}"#)
        XCTAssertEqual(list.records.count, 2)
        XCTAssertEqual(list.records[0], PersonalRecord(id: "p1", exerciseId: "e1", exerciseName: "Développé couché", type: "weight", value: 100,
                                                       reps: 1, weightKg: 100, sessionId: "s1", achievedAt: "2026-12-10T18:00:00Z"))
        XCTAssertEqual(list.records[0].achievedDay, DayKey("2026-12-10"))
        let squat = list.records[1]
        XCTAssertEqual(squat.exerciseId, "3")
        XCTAssertEqual(squat.exerciseName, "Squat")
        XCTAssertEqual(squat.type, "e1rm")
        XCTAssertEqual(squat.estimatedOneRepMaxKg, 140.5)
        XCTAssertEqual(squat.id, "3:e1rm:2026-12-11", "identifiant stable fabriqué quand il manque")

        XCTAssertEqual(try decode(PersonalRecordList.self, #"{"records":[{"id":1}]}"#).records.map(\.id), ["1"])
        XCTAssertEqual(try decode(PersonalRecordList.self, #"[{"id":"a"},42]"#).records.map(\.id), ["a"])
        XCTAssertEqual(try decode(PersonalRecordList.self, "{}").records, [])
    }

    // MARK: Charge

    func testLoadSummaryList() throws {
        let summary = try decode(LoadSummary.self, #"{"from":"2026-12-01","to":"2026-12-14","totalSets":48,"totalVolume":21000,"groups":[{"muscle":"chest","sets":14,"volume":7000,"sessions":3},{"muscleGroup":"back","sets":"16"},{"sets":3},"illisible"]}"#)
        XCTAssertEqual(summary.from, "2026-12-01")
        XCTAssertEqual(summary.to, "2026-12-14")
        XCTAssertEqual(summary.totalSets, 48)
        XCTAssertEqual(summary.totalVolumeKg, 21000)
        XCTAssertEqual(summary.groups, [MuscleLoad(muscle: "chest", sets: 14, volumeKg: 7000, sessions: 3), MuscleLoad(muscle: "back", sets: 16)])
    }

    func testLoadSummaryDictionaryAndNested() throws {
        let dict = try decode(LoadSummary.self, #"{"summary":{"muscles":{"legs":{"sets":12,"volumeKg":9000},"chest":10,"bad":"x"}}}"#)
        XCTAssertEqual(dict.groups, [MuscleLoad(muscle: "chest", sets: 10), MuscleLoad(muscle: "legs", sets: 12, volumeKg: 9000)])

        let bare = try decode(LoadSummary.self, #"[{"name":"shoulders","setCount":6}]"#)
        XCTAssertEqual(bare.groups, [MuscleLoad(muscle: "shoulders", sets: 6)])
        XCTAssertEqual(bare.groups.first?.id, "shoulders")

        XCTAssertEqual(try decode(LoadSummary.self, "{}").groups, [])
    }
}
