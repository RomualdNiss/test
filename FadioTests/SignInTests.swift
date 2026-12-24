import Supabase
import UIKit
import XCTest
@testable import Fadio

/// L'écran de connexion : les raisons d'échec affichées, et le logo Google.
final class SignInTests: XCTestCase {
    /// La vraie raison d'un échec de connexion, et rien du tout quand on annule.
    func testSignInProblemsSayWhatHappened() throws {
        func api(_ code: String, _ message: String) throws -> AuthError {
            let response = try XCTUnwrap(HTTPURLResponse(url: URL(string: "https://demo.invalid")!, statusCode: 400,
                                                         httpVersion: nil, headerFields: nil))
            return .api(message: message, errorCode: ErrorCode(code), underlyingData: Data(), underlyingResponse: response)
        }
        XCTAssertNil(SignInProblem.message(for: CancellationError()))
        XCTAssertNil(SignInProblem.message(for: AuthError.pkceGrantCodeExchange(message: "refusé", error: "access_denied")))
        XCTAssertEqual(SignInProblem.message(for: URLError(.notConnectedToInternet)), String(localized: "signin.error.offline"))
        XCTAssertEqual(SignInProblem.message(for: try api("invalid_credentials", "x")), String(localized: "signin.error.credentials"))
        XCTAssertEqual(SignInProblem.message(for: try api("otp_expired", "x")), String(localized: "signin.error.code"))
        let unknown = try XCTUnwrap(SignInProblem.message(for: try api("new_code", "Something odd")))
        XCTAssertTrue(unknown.contains("Something odd (new_code)"), unknown)
    }

    func testGoogleLogoShipsWithTheApp() {
        XCTAssertNotNil(UIImage(named: "google-g"))
    }
}
