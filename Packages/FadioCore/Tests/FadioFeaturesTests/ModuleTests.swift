import XCTest
@testable import FadioFeatures

final class ModuleTests: XCTestCase {
    func testModuleLinks() {
        XCTAssertNotNil(FadioFeatures.self)
    }
}
