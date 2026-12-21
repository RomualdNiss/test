import XCTest
@testable import FadioCore

final class ModelsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testProfileFromDocumentation() throws {
        let profile = try decode(UserProfile.self, #"{"id":"uuid","username":"alex","displayName":"Alex","sex":"male","birthDate":"1994-03-02","heightCm":178,"currentWeightKg":81.4,"currentWeightSource":"journal","goalType":"lose","targetWeightKg":76,"weeklyTargetKg":-0.5,"activityLevel":"light","trainingDaysPerWeek":4,"timezone":"Europe/Paris","units":"metric","language":"fr","onboardingCompleted":true}"#)
        XCTAssertEqual(profile.sexValue, .male)
        XCTAssertEqual(profile.goalTypeValue, .lose)
        XCTAssertEqual(profile.birthDay, DayKey("1994-03-02"))
        XCTAssertEqual(profile.timeZone.identifier, "Europe/Paris")
    }

    func testProfileToleratesUnknownValuesAndMissingFields() throws {
        let profile = try decode(UserProfile.self, #"{"id":"u","sex":"nouveau","timezone":"Pas/UnFuseau"}"#)
        XCTAssertNil(profile.sexValue)
        XCTAssertEqual(profile.timeZone.identifier, "Europe/Paris")
    }

    func testOnboardingStatus() throws {
        let status = try decode(OnboardingStatus.self, #"{"completed":false,"canComplete":false,"missingRequiredFields":["birthDate"],"requiredFields":["sex","birthDate","heightCm","currentWeightKg"],"profileCompletionScore":70,"tutorialCompletedAt":null}"#)
        XCTAssertFalse(status.completed)
        XCTAssertEqual(status.requiredFields?.first, "sex")
        let live = try decode(OnboardingStatus.self, #"{"completed":true,"requiredFields":[{"key":"heightCm","label":"Taille"},"sex",null]}"#)
        XCTAssertEqual(live.requiredFields, ["heightCm", "sex"])
        XCTAssertTrue(live.completed)
        XCTAssertEqual(status.missing, ["birthDate"])
        XCTAssertEqual(try decode(OnboardingStatus.self, #"{"completed":true}"#).missing, [])
    }

    func testPatchOnlySendsFieldsThatAreSet() throws {
        let request = try Endpoints.completeOnboarding(ProfilePatch(sex: .female, birthDate: DayKey("1996-05-14"), heightCm: 165))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/onboarding/complete")
        XCTAssertEqual(body(request), #"{"birthDate":"1996-05-14","heightCm":165,"sex":"female"}"#)
    }

    func testGoalPlanDraftEncoding() throws {
        let draft = GoalPlanDraft(goalType: .lose, targetWeightKg: 76, pace: .init(mode: .weekly, weeklyKg: 0.5), stepGoal: 9000)
        XCTAssertEqual(body(try Endpoints.goalPlanPreview(draft)), #"{"goalType":"lose","pace":{"mode":"weekly","weeklyKg":0.5},"stepGoal":9000,"targetWeightKg":76}"#)
        XCTAssertEqual(try Endpoints.saveGoalPlan(draft).path, "/goal-plan")
    }

    func testGoalPlanPreviewFromDocumentation() throws {
        let preview = try decode(GoalPlanPreview.self, #"{"today":"2026-12-16","canSave":true,"issues":{},"pace":{"weeklyKg":0.5,"dailyKcal":550,"etaDate":"2027-03-01","errors":[]},"plan":{"kcalInGoal":2140,"tdee":2690,"settingsPatch":{"kcalInGoal":2140,"proteinGoal":163,"fatGoal":70,"carbsGoal":221}},"save":{"profile":{"goalType":"lose","weeklyTargetKg":-0.5},"settings":{"kcalInGoal":2140}},"draft":{"goalType":"lose"}}"#)
        XCTAssertTrue(preview.canSave)
        XCTAssertEqual(preview.plan?.settingsPatch?.proteinGoal, 163)
        XCTAssertEqual(preview.pace?.etaDate, "2027-03-01")
        XCTAssertTrue(preview.issueMessages().isEmpty)
    }

    func testGoalPlanIssuesInAnyShape() throws {
        let preview = try decode(GoalPlanPreview.self, #"{"canSave":false,"issues":{"pace":["Rythme trop rapide"],"body":{"message":"Taille manquante"},"steps":[{"message":"Trop de pas","code":"x"}]}}"#)
        XCTAssertFalse(preview.canSave)
        XCTAssertEqual(preview.issueMessages().map(\.message), ["Taille manquante", "Rythme trop rapide", "Trop de pas"])
    }

    func testDaySummaryFromDocumentation() throws {
        let day = try decode(DaySummary.self, #"{"date":"2026-12-16","hasEntry":true,"planLevel":"intermediate","entry":{"id":812,"date":"2026-12-16","kcalIn":1850,"kcalOut":2620,"balance":-770,"steps":9400,"water":1.75,"weight":81.4,"p":142,"c":190,"f":58,"sleepHours":7.5,"notes":""},"energy":{"kcalIn":1850,"tef":185,"kcalOut":2620,"balance":-770,"activeKcal":610},"goals":{"kcalIn":2380,"kcalInBase":2250,"kcalInAdaptiveBonus":130,"kcalInAdaptive":true,"macros":{"proteinGoal":165,"carbsGoal":262,"fatGoal":75},"activeKcal":480,"totalOut":2750,"balance":-500,"steps":9000,"hydration":2.5},"status":{"kcalIn":{"status":"under","remaining":530},"balance":{"status":"on_target"}},"targets":{},"settings":{}}"#)
        XCTAssertEqual(day.status?.kcalIn?.remaining, 530)
        XCTAssertEqual(day.goals?.kcalInAdaptiveBonus, 130)
        XCTAssertEqual(day.entry?.water, 1.75)
        XCTAssertEqual(try decode(DaySummary.self, #"{"date":"2026-12-17","hasEntry":false}"#).entry, nil)
    }

    func testRoutes() throws {
        XCTAssertEqual(Endpoints.day().path, "/days/today")
        XCTAssertEqual(Endpoints.day(DayKey("2026-12-16")).path, "/days/2026-12-16")
        XCTAssertEqual(Endpoints.deleteAccount().method, .delete)
        XCTAssertEqual(Endpoints.deleteAccount().path, "/account")
        XCTAssertEqual(Endpoints.refreshGoalPlan().path, "/goal-plan/refresh")
        let water = try Endpoints.logWater(liters: 0.25, on: DayKey("2026-12-16")!)
        XCTAssertEqual(body(water), #"{"date":"2026-12-16","type":"hydration","water":0.25}"#)
        XCTAssertNotNil(water.idempotencyKey)
    }
}
