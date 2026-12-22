import XCTest
@testable import FadioFeatures

final class AppearanceTests: XCTestCase {
    func testLightIsTheInitialThemeAndChoicesSurvive() {
        XCTAssertEqual(AppearancePreference(stored: nil), .light)
        XCTAssertEqual(AppearancePreference(stored: "inconnu"), .light)
        for choice in AppearancePreference.allCases {
            XCTAssertEqual(AppearancePreference(stored: choice.rawValue), choice)
        }
        XCTAssertEqual(AppearancePreference.allCases, [.light, .dark, .system])
    }

    func testWidgetsFollowTheIPhoneUntilAChoiceIsMade() {
        XCTAssertEqual(AppearancePreference(widgetStored: nil), .system)
        XCTAssertEqual(AppearancePreference(widgetStored: "inconnu"), .system)
        for choice in AppearancePreference.allCases {
            XCTAssertEqual(AppearancePreference(widgetStored: choice.rawValue), choice)
        }
    }
}
