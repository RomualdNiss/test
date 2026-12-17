import XCTest
@testable import FadioCore

final class ClientErrorsTests: XCTestCase {
    func testReportFromDocumentation() throws {
        let request = try Endpoints.reportClientError(ClientErrorReport(message: "TypeError: …", stack: "…", url: "/"))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/client-errors")
        XCTAssertNil(request.idempotencyKey)
        XCTAssertEqual(String(decoding: request.body ?? Data(), as: UTF8.self), #"{"message":"TypeError: …","stack":"…","url":"\/"}"#)
    }

    func testReportIsTruncated() {
        let report = ClientErrorReport(message: String(repeating: "m", count: 5_000), stack: String(repeating: "s", count: 20_000))
        XCTAssertEqual(report.message.count, ClientErrorReport.maxMessageLength)
        XCTAssertEqual(report.stack?.count, ClientErrorReport.maxStackLength)
        XCTAssertNil(report.url)
    }
}
