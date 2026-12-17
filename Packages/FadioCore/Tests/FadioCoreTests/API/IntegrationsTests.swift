import XCTest
@testable import FadioCore

final class IntegrationsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testStatusFromDocumentation() throws {
        let status = try decode(IntegrationsStatus.self, #"{"providers":{"appleHealth":{"connected":true,"bridge":{"active":true,"tokenHint":"…a1b2c3"}}}}"#)
        let apple = try XCTUnwrap(status.state(for: .appleHealth))
        XCTAssertTrue(apple.connected)
        XCTAssertEqual(apple.bridge, BridgeState(active: true, tokenHint: "…a1b2c3"))
        XCTAssertNil(status.state(for: .garmin))
    }

    func testStatusToleratesUnknownProvidersAndOddKeys() throws {
        let status = try decode(IntegrationsStatus.self, #"{"providers":{"garmin":{"connected":false,"lastSyncAt":"2026-12-01T00:00:00Z"},"strava":{"connected":true},"my-fitness-pal":{"connected":true},"broken":42}}"#)
        XCTAssertEqual(status.providers.keys.sorted(), ["garmin", "my-fitness-pal", "strava"])
        XCTAssertEqual(status.state(for: .garmin)?.lastSyncAt, "2026-12-01T00:00:00Z")
        XCTAssertEqual(status.state(for: .myFitnessPal)?.connected, true)
        XCTAssertEqual(try decode(IntegrationsStatus.self, #"{}"#).providers, [:])
    }

    func testProviderKeys() {
        XCTAssertEqual(IntegrationProvider(key: "appleHealth"), .appleHealth)
        XCTAssertEqual(IntegrationProvider(key: "apple-health"), .appleHealth)
        XCTAssertEqual(IntegrationProvider(key: "apple_health"), .appleHealth)
        XCTAssertEqual(IntegrationProvider(key: "MyFitnessPal"), .myFitnessPal)
        XCTAssertNil(IntegrationProvider(key: "strava"))
    }

    func testProviderRoutes() {
        for (request, suffix) in [(Endpoints.connectIntegration(.garmin), "connect"),
                                  (Endpoints.disconnectIntegration(.garmin), "disconnect"),
                                  (Endpoints.syncIntegration(.garmin), "sync")] {
            XCTAssertEqual(request.method, .post)
            XCTAssertEqual(request.path, "/integrations/garmin/\(suffix)")
            XCTAssertNotNil(request.idempotencyKey)
            XCTAssertNil(request.body)
        }
        XCTAssertEqual(Endpoints.integrations().path, "/integrations")
        XCTAssertEqual(Endpoints.integrations().method, .get)
    }

    func testConnectResult() throws {
        let oauth = try decode(IntegrationConnectResult.self, #"{"ok":true,"authUrl":"https://connect.garmin.com/oauth?x=1"}"#)
        XCTAssertEqual(oauth.authUrl?.host, "connect.garmin.com")
        XCTAssertNil(try decode(IntegrationConnectResult.self, #"{"ok":true,"connected":true}"#).authUrl)
        XCTAssertNil(try decode(IntegrationConnectResult.self, #"{"authUrl":"javascript:alert(1)"}"#).authUrl, "seules les URL web sont ouvertes")
    }

    func testBridgeTokenFromDocumentation() throws {
        let create = Endpoints.createAppleHealthBridgeToken()
        XCTAssertEqual(create.method, .post)
        XCTAssertEqual(create.path, "/integrations/apple-health/bridge-token")
        XCTAssertEqual(Endpoints.revokeAppleHealthBridgeToken().method, .delete)
        XCTAssertEqual(Endpoints.revokeAppleHealthBridgeToken().path, "/integrations/apple-health/bridge-token")

        let result = try decode(BridgeTokenResult.self, #"{"ok":true,"token":"ftah_…","webhookUrl":"https://fittrack.pixelprestige.fr/api/v2/integrations/apple-health/ingest","bridge":{"active":true,"tokenHint":"a1b2c3"}}"#)
        XCTAssertEqual(result.token, "ftah_…")
        XCTAssertEqual(result.webhookUrl?.path, "/api/v2/integrations/apple-health/ingest")
        XCTAssertEqual(result.bridge?.tokenHint, "a1b2c3")
    }

    func testIngestFromDocumentation() throws {
        let payload = HealthIngestPayload(entries: [HealthIngestEntry(date: DayKey("2026-12-16")!, steps: 10432, weight: 81.2)])
        let request = try Endpoints.ingestAppleHealth(payload)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/integrations/apple-health/ingest")
        XCTAssertNotNil(request.idempotencyKey, "l'ingest est idempotent")
        XCTAssertEqual(body(request), #"{"entries":[{"date":"2026-12-16","steps":10432,"weight":81.2}]}"#)
    }

    func testIngestPayloadDropsEmptyDedupesAndSorts() throws {
        let d1 = DayKey("2026-12-15")!, d2 = DayKey("2026-12-16")!
        let payload = HealthIngestPayload(entries: [
            HealthIngestEntry(date: d2, steps: 1),
            HealthIngestEntry(date: d1, sleepHours: 7.5, restingHr: 52, hrv: 61, activeKcal: 430),
            HealthIngestEntry(date: d2, steps: 2),
            HealthIngestEntry(date: DayKey("2026-12-14")!),
        ])
        XCTAssertEqual(payload.entries.map(\.date), [d1, d2])
        XCTAssertEqual(payload.entries.last?.steps, 2)
        XCTAssertEqual(String(decoding: try JSONCoding.encoder.encode(payload.entries[0]), as: UTF8.self),
                       #"{"activeKcal":430,"date":"2026-12-15","hrv":61,"restingHr":52,"sleepHours":7.5}"#)
    }

    func testIngestBatches() {
        let days = (0..<5).map { HealthIngestEntry(date: DayKey("2026-12-10")!.adding(days: $0), steps: 100) }
        let payload = HealthIngestPayload(entries: days)
        XCTAssertEqual(payload.batches(maxEntries: 2).map(\.entries.count), [2, 2, 1])
        XCTAssertEqual(payload.batches(maxEntries: 10).count, 1)
        XCTAssertEqual(HealthIngestPayload(entries: []).batches(maxEntries: 2).count, 0)
    }

    func testIngestResult() throws {
        let duplicate = try decode(HealthIngestResult.self, #"{"duplicate":true}"#)
        XCTAssertTrue(duplicate.duplicate)
        XCTAssertEqual(try decode(HealthIngestResult.self, #"{"ok":true,"accepted":3}"#).accepted, 3)
    }
}
