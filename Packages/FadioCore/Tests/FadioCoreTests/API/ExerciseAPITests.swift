import XCTest
@testable import FadioCore

final class ExerciseAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private let catalogJSON = #"{"exercises":[{"id":"uuid","key":"bench_press","name":"Développé couché","category":"strength","primaryMuscle":"chest","equipment":"barbell","defaultUnit":"kg"}]}"#

    // MARK: Modèles

    func testCatalogFromDocumentation() throws {
        let page = try decode(ExerciseCatalogPage.self, catalogJSON)
        XCTAssertEqual(page.exercises.count, 1)
        let bench = try XCTUnwrap(page.exercises.first)
        XCTAssertEqual(bench.id, "uuid")
        XCTAssertEqual(bench.key, "bench_press")
        XCTAssertEqual(bench.categoryValue, .strength)
        XCTAssertEqual(bench.defaultUnitValue, .kg)
        XCTAssertEqual(bench.primaryMuscle, "chest")
        XCTAssertFalse(bench.isArchived)
        XCTAssertEqual(bench.displayName, "Développé couché")
    }

    func testExerciseToleratesNumericIdsUnknownValuesAndBadElements() throws {
        let page = try decode(ExerciseCatalogPage.self, #"{"exercises":[{"id":42,"name":"Squat","category":"nouveau","defaultUnit":"stone","label":"Squat barre basse","archivedAt":"2026-12-01T00:00:00Z"},{"name":"sans id"},"pas un objet"]}"#)
        XCTAssertEqual(page.exercises.count, 1)
        let squat = try XCTUnwrap(page.exercises.first)
        XCTAssertEqual(squat.id, "42")
        XCTAssertNil(squat.categoryValue)
        XCTAssertNil(squat.defaultUnitValue)
        XCTAssertTrue(squat.isArchived)
        XCTAssertEqual(squat.displayName, "Squat barre basse")
    }

    func testCatalogAcceptsBareArrayAndEmptyObject() throws {
        XCTAssertEqual(try decode(ExerciseCatalogPage.self, #"[{"id":"a"},{"id":"b"}]"#).exercises.map(\.id), ["a", "b"])
        XCTAssertEqual(try decode(ExerciseCatalogPage.self, "{}").exercises, [])
    }

    func testEnvelopeAcceptsEmptyObject() throws {
        XCTAssertNil(try decode(ExerciseEnvelope.self, #"{"exercise":{}}"#).exercise)
        XCTAssertEqual(try decode(ExerciseEnvelope.self, #"{"exercise":{"id":"x"}}"#).exercise?.id, "x")
    }

    func testAdoptPreviewFromDocumentationAndFlat() throws {
        XCTAssertEqual(try decode(ExerciseAdoptPreview.self, #"{"preview":{"sessions":12,"routines":2}}"#), ExerciseAdoptPreview(sessions: 12, routines: 2))
        XCTAssertEqual(try decode(ExerciseAdoptPreview.self, #"{"sessions":1}"#), ExerciseAdoptPreview(sessions: 1, routines: nil))
    }

    func testPreferencesShapes() throws {
        let overrides = try decode(ExercisePreferences.self, #"{"overrides":{"e1":"kg"}}"#)
        XCTAssertEqual(overrides.units["e1"], "kg")
        let dicts = try decode(ExercisePreferences.self, #"{"units":{"e1":"lb"},"labels":{"e1":"Mon squat"}}"#)
        XCTAssertEqual(dicts.unit(for: "e1"), .lb)
        XCTAssertEqual(dicts.label(for: "e1"), "Mon squat")
        XCTAssertNil(dicts.unit(for: "e2"))

        let lists = try decode(ExercisePreferences.self, #"{"units":[{"exerciseId":7,"unit":"time"}],"labels":[{"exerciseId":"e2","value":"Tirage"}]}"#)
        XCTAssertEqual(lists.unit(for: "7"), .time)
        XCTAssertEqual(lists.label(for: "e2"), "Tirage")

        let combined = try decode(ExercisePreferences.self, #"{"preferences":[{"exerciseId":"e3","unit":"kg","label":"Presse"}]}"#)
        XCTAssertEqual(combined.unit(for: "e3"), .kg)
        XCTAssertEqual(combined.label(for: "e3"), "Presse")

        let root = try decode(ExercisePreferences.self, #"{"e4":"distance"}"#)
        XCTAssertEqual(root.unit(for: "e4"), .distance)
        XCTAssertEqual(root.labels, [:])
    }

    // MARK: Routes

    func testCatalogRouteAndQuery() {
        let plain = Endpoints.exercises()
        XCTAssertEqual(plain.method, .get)
        XCTAssertEqual(plain.path, "/workouts/exercises")
        XCTAssertEqual(plain.query, [:])
        XCTAssertEqual(plain.headers, [:])
        XCTAssertNil(plain.idempotencyKey)

        let filtered = Endpoints.exercises(ExerciseQuery(text: "  squat ", category: .strength, scope: .custom, includeArchived: true, limit: 50), etag: "W/\"abc\"")
        XCTAssertEqual(filtered.query, ["q": "squat", "category": "strength", "scope": "custom", "includeArchived": "1", "limit": "50"])
        XCTAssertEqual(filtered.headers, ["If-None-Match": "W/\"abc\""])

        XCTAssertEqual(Endpoints.exercises(ExerciseQuery(text: "   ")).query, [:])
    }

    func testCustomExerciseRoutes() throws {
        let create = try Endpoints.createExercise(ExerciseInput(name: "Goblet squat", category: .strength, secondaryMuscles: ["glutes"], equipment: "dumbbell", defaultUnit: "kg"))
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/workouts/exercises")
        XCTAssertNotNil(create.idempotencyKey)
        XCTAssertEqual(body(create), #"{"category":"strength","defaultUnit":"kg","equipment":"dumbbell","name":"Goblet squat","secondaryMuscles":["glutes"]}"#)

        let update = try Endpoints.updateExercise("e1", ExerciseInput(name: "Goblet"))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/workouts/exercises/e1")
        XCTAssertEqual(body(update), #"{"name":"Goblet"}"#)

        let archive = Endpoints.archiveExercise("e1")
        XCTAssertEqual(archive.method, .delete)
        XCTAssertEqual(archive.path, "/workouts/exercises/e1")
        XCTAssertNil(archive.body)

        let restore = Endpoints.restoreExercise("e1")
        XCTAssertEqual(restore.method, .post)
        XCTAssertEqual(restore.path, "/workouts/exercises/e1/restore")
    }

    func testAdoptRoutes() throws {
        let preview = Endpoints.adoptExercisePreview("e1")
        XCTAssertEqual(preview.method, .get)
        XCTAssertEqual(preview.path, "/workouts/exercises/e1/adopt")

        let adopt = try Endpoints.adoptExercise("e1", name: "Presse")
        XCTAssertEqual(adopt.method, .post)
        XCTAssertEqual(adopt.path, "/workouts/exercises/e1/adopt")
        XCTAssertEqual(body(adopt), #"{"name":"Presse"}"#)
    }

    func testUnitLabelAndPreferenceRoutes() throws {
        XCTAssertEqual(Endpoints.exerciseUnits().path, "/workouts/exercise-units")
        XCTAssertEqual(Endpoints.exercisePreferences().path, "/workouts/exercise-preferences")

        let unit = try Endpoints.setExerciseUnit("e1", unit: .duration)
        XCTAssertEqual(unit.method, .put)
        XCTAssertEqual(unit.path, "/workouts/exercise-units/e1")
        XCTAssertEqual(body(unit), #"{"unit":"duration"}"#)

        let label = try Endpoints.setExerciseLabel("e1", label: "Squat barre basse")
        XCTAssertEqual(label.method, .put)
        XCTAssertEqual(label.path, "/workouts/exercise-labels/e1")
        XCTAssertEqual(body(label), #"{"label":"Squat barre basse"}"#)
    }

    // MARK: Catalogue avec ETag

    func testCatalogStoreKeepsBodyAndETag() throws {
        var store = ExerciseCatalogStore(query: ExerciseQuery(category: .strength))
        XCTAssertEqual(store.request.headers, [:], "Pas d'If-None-Match sans catalogue gardé")
        XCTAssertEqual(store.request.query, ["category": "strength"])
        XCTAssertEqual(store.exercises, [])

        let first = Date(timeIntervalSince1970: 1_000)
        let update = try store.apply(json(200, catalogJSON, headers: ["ETag": "\"v1\""]), at: first)
        XCTAssertEqual(update, .replaced)
        XCTAssertEqual(store.etag, "\"v1\"")
        XCTAssertEqual(store.updatedAt, first)
        XCTAssertEqual(store.exercises.map(\.id), ["uuid"])
        XCTAssertEqual(store.request.headers, ["If-None-Match": "\"v1\""])
    }

    func testCatalogStoreNotModifiedKeepsCache() throws {
        var store = ExerciseCatalogStore()
        try store.apply(json(200, catalogJSON, headers: ["etag": "\"v1\""]))
        let later = Date(timeIntervalSince1970: 2_000)
        let update = try store.apply(HTTPResponse(status: 304), at: later)
        XCTAssertEqual(update, .unchanged)
        XCTAssertEqual(store.exercises.map(\.id), ["uuid"])
        XCTAssertEqual(store.etag, "\"v1\"")
        XCTAssertEqual(store.updatedAt, later)
    }

    func testCatalogStoreErrors() throws {
        var empty = ExerciseCatalogStore()
        XCTAssertThrowsError(try empty.apply(HTTPResponse(status: 304))) {
            XCTAssertEqual($0 as? ExerciseCatalogStore.Failure, .notModifiedWithoutCache)
        }
        XCTAssertThrowsError(try empty.apply(json(500, "{}"))) {
            XCTAssertEqual($0 as? ExerciseCatalogStore.Failure, .unexpectedStatus(500))
        }

        var store = ExerciseCatalogStore()
        try store.apply(json(200, catalogJSON, headers: ["etag": "\"v1\""]))
        // Un corps illisible ne remplace pas le catalogue gardé.
        XCTAssertThrowsError(try store.apply(json(200, "pas du json", headers: ["etag": "\"v2\""])))
        XCTAssertEqual(store.etag, "\"v1\"")
        XCTAssertEqual(store.exercises.count, 1)
    }

    func testCatalogStoreSurvivesPersistence() throws {
        var store = ExerciseCatalogStore(query: ExerciseQuery(text: "curl", scope: .custom, includeArchived: true, limit: 10))
        try store.apply(json(200, catalogJSON, headers: ["etag": "\"v1\""]))
        let data = try JSONEncoder().encode(store)
        let restored = try JSONDecoder().decode(ExerciseCatalogStore.self, from: data)
        XCTAssertEqual(restored, store)
        XCTAssertEqual(restored.request, store.request)
    }
}
