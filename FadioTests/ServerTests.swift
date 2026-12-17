#if DEBUG
import XCTest
import FadioCore
@testable import Fadio

/// Seul le workflow isolé copie la configuration dans le bundle de tests.
final class ServerTests: XCTestCase {
    @MainActor
    func testRealAccount() async throws {
        guard let file = Bundle(for: ServerTests.self).url(forResource: "Secrets", withExtension: "xcconfig") else {
            throw XCTSkip("Compte de test absent")
        }
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
        func field(_ key: String) throws -> String {
            let prefix = key + " = "
            let line = try XCTUnwrap(lines.first { $0.hasPrefix(prefix) })
            return String(line.dropFirst(prefix.count))
        }
        let model = try XCTUnwrap(AppModel.current)
        var step = "connexion"
        do {
            _ = try await model.supabase.auth.signIn(email: field("FITTRACK_E2E_EMAIL"), password: field("FITTRACK_E2E_PASSWORD"))
            step = "session au trousseau"
            _ = try await model.supabase.auth.session
            step = "profil et inscription"
            await model.route()
            XCTAssertTrue(model.phase == .ready || model.phase == .onboarding)
            XCTAssertNotNil(model.profile)
            step = "journée"
            let day: DaySummary = try await model.api.send(Endpoints.day())
            XCTAssertNotNil(day.energy)
            XCTAssertNotNil(day.goals)
            step = "réglages"
            let _: UserSettings = try await model.api.send(Endpoints.settings())
            let providers: IntegrationsStatus = try await model.api.send(Endpoints.integrations())
            XCTAssertNotNil(providers.state(for: .myFitnessPal))
            step = "nutrition"
            let foods: FoodSearchResult = try await model.api.send(Endpoints.searchFoods("riz", limit: 2))
            XCTAssertFalse(foods.foods.isEmpty)
            let barcode: BarcodeLookupResult = try await model.api.send(Endpoints.foodByBarcode("3017620422003"))
            XCTAssertNotNil(barcode.food)
            let history: LenientList<FoodHistoryItem> = try await model.api.send(Endpoints.foodHistory())
            XCTAssertNotNil(history.items.first?.count)
            step = "séances"
            let page: WorkoutSessionPage = try await model.api.send(Endpoints.workoutSessions())
            let session = try XCTUnwrap(page.sessions.first { $0.status == "completed" })
            let detail: WorkoutSessionEnvelope = try await model.api.send(Endpoints.workoutSession(session.id))
            XCTAssertFalse(detail.session?.exercises?.isEmpty ?? true)
            let programs: RoutineList = try await model.api.send(Endpoints.routines())
            XCTAssertFalse(programs.routines.isEmpty)
            step = "reprise hors ligne"
            struct Offline: APISending {
                func send(_ request: APIRequest) async throws -> HTTPResponse {
                    throw APIError(kind: .transport)
                }
            }
            let store = MemoryQueueStore()
            let offline = try OfflineQueue(store: store, sender: Offline())
            let date = try XCTUnwrap(day.day)
            try await offline.enqueue(Endpoints.logWater(liters: 0.1, on: date))
            let interrupted = await offline.flush()
            XCTAssertEqual(interrupted, .offline)
            let resumed = try OfflineQueue(store: store, sender: model.api)
            let sent = await resumed.flush()
            let failed = await resumed.failed
            XCTAssertEqual(sent, .drained)
            XCTAssertTrue(failed.isEmpty)
            let refreshed: DaySummary = try await model.api.send(Endpoints.day(date))
            let water = try XCTUnwrap(refreshed.entry?.water)
            XCTAssertTrue(abs(water - (day.entry?.water ?? 0) - 0.1) < 0.001)
            step = "export"
            let result = try await model.api.send(Endpoints.export(.journal))
            XCTAssertFalse(result.body.isEmpty)
        } catch let error as APIError {
            let reference = error.payload?.requestId.flatMap(UUID.init(uuidString:))?.uuidString ?? "-"
            XCTFail("Échec du contrôle serveur — \(step) / \(error.kind) / HTTP \(error.status ?? 0) / \(reference)")
        } catch {
            // Les détails de l’erreur peuvent contenir des données du compte.
            XCTFail("Échec du contrôle serveur — " + step)
        }
        try? await model.supabase.auth.signOut(scope: .local)
    }
}
#endif
