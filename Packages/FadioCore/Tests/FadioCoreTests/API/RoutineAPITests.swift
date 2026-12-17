import XCTest
@testable import FadioCore

final class RoutineAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testRoutineListFromDocumentation() throws {
        let list = try decode(RoutineList.self, #"{"routines":[{"id":"uuid","name":"PPL","days":[{"id":"uuid","name":"Push","dayIndex":0,"exercises":[]}]}]}"#)
        let ppl = try XCTUnwrap(list.routines.first)
        XCTAssertEqual(ppl.name, "PPL")
        XCTAssertEqual(ppl.sortedDays.map(\.name), ["Push"])
        XCTAssertEqual(ppl.sortedDays.first?.sortedExercises, [])
        XCTAssertFalse(ppl.isArchived)
    }

    func testRoutineEnvelopeAcceptsEmptyObject() throws {
        XCTAssertNil(try decode(RoutineEnvelope.self, #"{"routine":{}}"#).routine)
        XCTAssertNil(try decode(RoutineEnvelope.self, "{}").routine)
    }

    func testFullRoutineIsSortedAndTolerant() throws {
        let envelope = try decode(RoutineEnvelope.self, #"""
        {"routine":{"id":1,"name":"Haut/Bas","archived":true,"days":[
          {"id":"d2","name":"Bas","dayIndex":1,"exercises":[]},
          {"id":"d1","name":"Haut","dayIndex":0,"exercises":[
            {"id":"r3","exerciseId":"e3","orderIndex":2,"targetSets":3,"repRangeMin":12},
            {"id":"r1","exerciseId":"e1","orderIndex":0,"targetSets":4,"repRangeMin":6,"repRangeMax":10,"restSecDefault":120,"supersetGroup":null,"exercise":{"id":"e1","name":"Développé couché"}},
            {"id":"r2","exerciseId":"e2","orderIndex":1,"targetSets":"pas un nombre","repRangeMin":8,"repRangeMax":8,"supersetGroup":"A"},
            {"pas":"un exercice"}
          ]}
        ]}}
        """#)
        let routine = try XCTUnwrap(envelope.routine)
        XCTAssertEqual(routine.id, "1")
        XCTAssertTrue(routine.isArchived)
        XCTAssertEqual(routine.sortedDays.map(\.id), ["d1", "d2"])
        let haut = try XCTUnwrap(routine.sortedDays.first)
        XCTAssertEqual(haut.sortedExercises.map(\.id), ["r1", "r2", "r3"])
        let bench = haut.sortedExercises[0]
        XCTAssertEqual(bench.displayName, "Développé couché")
        XCTAssertEqual(bench.restSecDefault, 120)
        XCTAssertNil(bench.supersetGroup)
        XCTAssertEqual(bench.target, SetTarget(sets: 4, reps: .range(6, 10)))
        XCTAssertEqual(haut.sortedExercises[1].target, SetTarget(sets: nil, reps: .exact(8)))
        XCTAssertEqual(haut.sortedExercises[1].supersetGroup, "A")
        XCTAssertEqual(haut.sortedExercises[2].target, SetTarget(sets: 3, reps: .atLeast(12)))
    }

    func testRoutineRoutes() throws {
        let list = Endpoints.routines()
        XCTAssertEqual(list.method, .get)
        XCTAssertEqual(list.path, "/workouts/routines")
        XCTAssertEqual(list.query, [:])
        XCTAssertEqual(Endpoints.routines(archived: true, limit: 20).query, ["archived": "1", "limit": "20"])

        let create = try Endpoints.createRoutine(RoutineInput(name: "PPL", description: "Push, Pull, Legs"))
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/workouts/routines")
        XCTAssertEqual(body(create), #"{"description":"Push, Pull, Legs","name":"PPL"}"#)

        XCTAssertEqual(Endpoints.routine("r1").path, "/workouts/routines/r1")

        let archive = try Endpoints.updateRoutine("r1", RoutineInput(archived: true))
        XCTAssertEqual(archive.method, .patch)
        XCTAssertEqual(archive.path, "/workouts/routines/r1")
        XCTAssertEqual(body(archive), #"{"archived":true}"#)

        let delete = Endpoints.deleteRoutine("r1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/routines/r1")
    }

    func testDayRoutes() throws {
        let add = try Endpoints.addRoutineDay(routineId: "r1", RoutineDayInput(name: "Push", dayIndex: 0))
        XCTAssertEqual(add.method, .post)
        XCTAssertEqual(add.path, "/workouts/routines/r1/days")
        XCTAssertEqual(body(add), #"{"dayIndex":0,"name":"Push"}"#)

        let update = try Endpoints.updateRoutineDay("d1", RoutineDayInput(name: "Pull"))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/workouts/routines/days/d1")
        XCTAssertEqual(body(update), #"{"name":"Pull"}"#)

        let delete = Endpoints.deleteRoutineDay("d1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/routines/days/d1")
    }

    func testRoutineExerciseRoutes() throws {
        let add = try Endpoints.addRoutineExercise(dayId: "d1", RoutineExerciseInput(exerciseId: "uuid", orderIndex: 0, targetSets: 4, repRangeMin: 6, repRangeMax: 10, restSecDefault: 120))
        XCTAssertEqual(add.method, .post)
        XCTAssertEqual(add.path, "/workouts/routines/days/d1/exercises")
        XCTAssertEqual(body(add), #"{"exerciseId":"uuid","orderIndex":0,"repRangeMax":10,"repRangeMin":6,"restSecDefault":120,"targetSets":4}"#)

        let update = try Endpoints.updateRoutineExercise("x1", RoutineExerciseInput(targetSets: 5))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/workouts/routines/exercises/x1")
        XCTAssertEqual(body(update), #"{"targetSets":5}"#)

        let delete = Endpoints.deleteRoutineExercise("x1")
        XCTAssertEqual(delete.method, .delete)
        XCTAssertEqual(delete.path, "/workouts/routines/exercises/x1")
    }

    func testSupersetGroupNullIsExplicit() throws {
        let clear = try Endpoints.updateRoutineExercise("x1", RoutineExerciseInput(supersetGroup: .some(nil)))
        XCTAssertEqual(body(clear), #"{"supersetGroup":null}"#)
        let set = try Endpoints.updateRoutineExercise("x1", RoutineExerciseInput(supersetGroup: "A"))
        XCTAssertEqual(body(set), #"{"supersetGroup":"A"}"#)
        let untouched = try Endpoints.updateRoutineExercise("x1", RoutineExerciseInput(notes: "lent"))
        XCTAssertEqual(body(untouched), #"{"notes":"lent"}"#)
    }

    func testScheduleFromDocumentation() throws {
        let request = try Endpoints.scheduleRoutine(RoutineScheduleInput(routineId: "uuid", startDate: try XCTUnwrap(DayKey("2027-01-04")), weekdays: [1, 3, 5], weeks: 4))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/workouts/schedule")
        XCTAssertEqual(body(request), #"{"routineId":"uuid","startDate":"2027-01-04","weekdays":[1,3,5],"weeks":4}"#)
    }

    func testCreatedIdPointersResolveOnDocumentedShapes() {
        XCTAssertEqual(OfflineQueue.extract(WorkoutResponsePointers.routine, from: Data(#"{"routine":{"id":"r9"}}"#.utf8))?.value, "r9")
        XCTAssertEqual(OfflineQueue.extract(WorkoutResponsePointers.routineDay, from: Data(#"{"day":{"id":"d9"}}"#.utf8))?.value, "d9")
        XCTAssertEqual(OfflineQueue.extract(WorkoutResponsePointers.routineExercise, from: Data(#"{"exercise":{"id":7}}"#.utf8))?.value, "7")
    }
}
