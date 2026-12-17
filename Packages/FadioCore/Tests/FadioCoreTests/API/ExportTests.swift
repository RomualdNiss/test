import XCTest
@testable import FadioCore

final class ExportTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    func testExportRoutesAreRawReads() {
        XCTAssertEqual(Endpoints.export(.journal), .get("/export"))
        XCTAssertEqual(Endpoints.export(.full), .get("/export-full"))
    }

    func testImportRoutesSendTheFileAsIs() {
        let file = Data(#"{"entries":[{"date":"2026-12-01","weight":82.1}],"replace":false}"#.utf8)

        let validate = Endpoints.validateImport(file: file)
        XCTAssertEqual(validate.method, .post)
        XCTAssertEqual(validate.path, "/import/validate")
        XCTAssertEqual(validate.body, file)
        XCTAssertNil(validate.idempotencyKey, "une vérification n'écrit rien")

        let journal = Endpoints.importJournal(file: file, idempotencyKey: "k1")
        XCTAssertEqual(journal.path, "/import")
        XCTAssertEqual(journal.body, file)
        XCTAssertEqual(journal.idempotencyKey, "k1")

        let full = Endpoints.importFull(file: file)
        XCTAssertEqual(full.path, "/import-full")
        XCTAssertNotNil(full.idempotencyKey)

        let sample = Endpoints.loadSample()
        XCTAssertEqual(sample.method, .post)
        XCTAssertEqual(sample.path, "/load-sample")
        XCTAssertNil(sample.body)
    }

    func testFilenames() {
        let day = DayKey("2026-12-17")!
        XCTAssertEqual(ExportKind.journal.suggestedFilename(on: day), "fadio-journal-2026-12-17.json")
        XCTAssertEqual(ExportKind.full.suggestedFilename(on: day), "fadio-full-2026-12-17.json")
        XCTAssertEqual(ExportFile.filename(contentDisposition: #"attachment; filename="fittrack-export.json""#), "fittrack-export.json")
        XCTAssertEqual(ExportFile.filename(contentDisposition: "attachment; filename=backup.json"), "backup.json")
        XCTAssertEqual(ExportFile.filename(contentDisposition: #"attachment; filename="../../etc/passwd""#), "passwd")
        XCTAssertNil(ExportFile.filename(contentDisposition: "attachment"))
        XCTAssertNil(ExportFile.filename(contentDisposition: #"attachment; filename="..""#))
        XCTAssertNil(ExportFile.filename(contentDisposition: nil))

        let withHeader = HTTPResponse(status: 200, headers: ["Content-Disposition": #"attachment; filename="a.json""#])
        XCTAssertEqual(ExportFile.filename(for: withHeader, kind: .full, on: day), "a.json")
        XCTAssertEqual(ExportFile.filename(for: HTTPResponse(status: 200), kind: .full, on: day), "fadio-full-2026-12-17.json")
    }

    func testImportResultShapes() throws {
        let ok = try decode(ImportResult.self, #"{"ok":true,"imported":12,"skipped":1,"warnings":["2026-12-01 : poids remplacé"]}"#)
        XCTAssertTrue(ok.succeeded)
        XCTAssertEqual(ok.imported, 12)
        XCTAssertEqual(ok.skipped, 1)
        XCTAssertEqual(ok.warnings.count, 1)

        let invalid = try decode(ImportResult.self, #"{"valid":false,"errors":[{"message":"Date invalide","line":3},{"code":"x"}]}"#)
        XCTAssertFalse(invalid.succeeded)
        XCTAssertEqual(invalid.errors, ["Date invalide"])

        let duplicate = try decode(ImportResult.self, #"{"duplicate":true}"#)
        XCTAssertTrue(duplicate.duplicate)
        XCTAssertTrue(try decode(ImportResult.self, #"{}"#).succeeded)
    }
}
