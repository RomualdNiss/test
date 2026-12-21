import XCTest
@testable import FadioFeatures

/// La pastille de type d'activité des cartes du fil : déduite de la séance partagée.
final class SocialActivityKindTests: XCTestCase {
    private func kind(_ json: String) throws -> SocialActivityKind? {
        SocialActivityKind.of(try JSONCoding.decoder.decode(SharedWorkoutSummary.self, from: Data(json.utf8)))
    }

    func testStrengthWhenLoadsOrSets() throws {
        XCTAssertEqual(try kind(#"{"durationMin":58,"volumeKg":6240,"sets":21}"#), .strength)
        XCTAssertEqual(try kind(#"{"exercises":[{"name":"Tractions","setCount":4}]}"#), .strength, "poids du corps : muscu aussi")
    }

    func testRunWhenDistanceOrRoute() throws {
        XCTAssertEqual(try kind(#"{"durationSec":2628,"distanceKm":8.42}"#), .run)
        XCTAssertEqual(try kind(#"{"route":[[48.0,2.0],[48.01,2.0]]}"#), .run)
        XCTAssertEqual(try kind(#"{"distanceKm":5,"volumeKg":100}"#), .run, "la distance l'emporte")
    }

    func testCardioWhenOnlyDurationOrCalories() throws {
        XCTAssertEqual(try kind(#"{"durationMin":30}"#), .cardio)
        XCTAssertEqual(try kind(#"{"calories":250}"#), .cardio)
    }

    func testNoPillWhenNothingIsKnown() throws {
        XCTAssertNil(try kind(#"{"name":"Séance"}"#))
    }
}
