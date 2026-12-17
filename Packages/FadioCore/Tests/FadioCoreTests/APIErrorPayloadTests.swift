import XCTest
@testable import FadioCore

final class APIErrorPayloadTests: XCTestCase {
    func testDecodesValidationError() throws {
        let json = """
        {
          "error": "validation-error",
          "code": "INVALID_SETTINGS_PATCH",
          "message": "Validation failed: stepGoal (out-of-range)",
          "fieldErrors": [
            { "field": "stepGoal", "reason": "out-of-range", "value": 999999, "expected": "0..100000" }
          ],
          "requestId": "4f1c"
        }
        """
        let payload = try JSONDecoder().decode(APIErrorPayload.self, from: Data(json.utf8))
        XCTAssertEqual(payload.error, "validation-error")
        XCTAssertEqual(payload.code, "INVALID_SETTINGS_PATCH")
        XCTAssertEqual(payload.requestId, "4f1c")
        XCTAssertEqual(payload.errors(for: "stepGoal").first?.value, .number(999_999))
        XCTAssertEqual(payload.errors(for: "stepGoal").first?.expected, "0..100000")
        XCTAssertTrue(payload.errors(for: "kcalInGoal").isEmpty)
    }

    func testMinimalErrorHasNoFieldErrors() throws {
        let payload = try JSONDecoder().decode(APIErrorPayload.self, from: Data(#"{"error":"not-found"}"#.utf8))
        XCTAssertEqual(payload.error, "not-found")
        XCTAssertEqual(payload.fieldErrors, [])
        XCTAssertNil(payload.requestId)
    }

    func testFieldValueCanBeAnyJSON() throws {
        let json = #"{"error":"x","fieldErrors":[{"field":"a","reason":"r","value":"txt"},{"field":"b","reason":"r","value":true},{"field":"c","reason":"r","value":null},{"field":"d","reason":"r","value":[1,{"k":"v"}]}]}"#
        let values = try JSONDecoder().decode(APIErrorPayload.self, from: Data(json.utf8)).fieldErrors.map(\.value)
        // `null` arrive comme une valeur absente (nil), comme un champ manquant.
        XCTAssertEqual(values, [.string("txt"), .bool(true), nil, .array([.number(1), .object(["k": .string("v")])])])
    }
}
