import XCTest
@testable import FadioCore

final class SettingsAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testSettingsFromDocumentation() throws {
        let settings = try decode(UserSettings.self, #"{"kcalInGoal":2250,"autoKcalGoal":true,"proteinGoal":165,"carbsGoal":230,"fatGoal":75,"macroGoalMode":"grams","stepGoal":9000,"hydrationGoal":2.5,"basalMetabolism":1780,"kcalPerStep":0.045,"outGoalMode":"deficit","deficitTarget":500,"goalPlan":{"level":"intermediate","kcalInMode":"adaptive","macroMode":"floors","proteinFloor":2,"proteinFloorUnit":"g/kg"},"mealSlots":[{"key":"breakfast","label":"Petit-déjeuner"}]}"#)
        XCTAssertEqual(settings.kcalInGoal, 2250)
        XCTAssertEqual(settings.autoKcalGoal, true)
        XCTAssertEqual(settings.proteinGoal, 165)
        XCTAssertEqual(settings.carbsGoal, 230)
        XCTAssertEqual(settings.fatGoal, 75)
        XCTAssertEqual(settings.macroGoalMode, "grams")
        XCTAssertEqual(settings.stepGoal, 9000)
        XCTAssertEqual(settings.hydrationGoal, 2.5)
        XCTAssertEqual(settings.basalMetabolism, 1780)
        XCTAssertEqual(settings.kcalPerStep, 0.045)
        XCTAssertEqual(settings.outGoalMode, "deficit")
        XCTAssertEqual(settings.deficitTarget, 500)
        XCTAssertEqual(settings.goalPlan, EnergyPlan(level: "intermediate", kcalInMode: "adaptive", macroMode: "floors", proteinFloor: 2, proteinFloorUnit: "g/kg"))
        XCTAssertEqual(settings.goalPlan?.isAdaptive, true)
        XCTAssertEqual(settings.mealSlots, [MealSlot(key: "breakfast", label: "Petit-déjeuner")])
        XCTAssertEqual(settings.resolvedMealSlots.map(\.key), ["breakfast"])
    }

    func testSettingsToleratesOddValues() throws {
        let settings = try decode(UserSettings.self, #"{"kcalInGoal":"2250","autoKcalGoal":1,"goalPlan":"oups","mealSlots":[{"label":"sans clé"},{"key":"lunch"}],"nouveau":{"x":1}}"#)
        XCTAssertEqual(settings.kcalInGoal, 2250)
        XCTAssertEqual(settings.autoKcalGoal, true)
        XCTAssertNil(settings.goalPlan)
        XCTAssertEqual(settings.mealSlots, [MealSlot(key: "lunch")])
        XCTAssertEqual(try decode(UserSettings.self, "{}").resolvedMealSlots.map(\.key), ["breakfast", "lunch", "dinner", "snack"])
    }

    func testUpdateSettingsBodyFromDocumentation() throws {
        let request = try Endpoints.updateSettings(SettingsPatch(stepGoal: 10000, hydrationGoal: 3))
        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.path, "/settings")
        XCTAssertEqual(body(request), #"{"hydrationGoal":3,"stepGoal":10000}"#)
        XCTAssertEqual(Endpoints.settings().path, "/settings")
    }

    func testSettingsPatchMergesOnlyTheEnergyPlanKeysSent() throws {
        let request = try Endpoints.updateSettings(SettingsPatch(goalPlan: EnergyPlan(kcalInMode: "fixed"), mealSlots: [MealSlot(key: "snack", label: "Goûter")]))
        XCTAssertEqual(body(request), #"{"goalPlan":{"kcalInMode":"fixed"},"mealSlots":[{"key":"snack","label":"Goûter"}]}"#)
    }

    func testGoalHistoryFromDocumentation() throws {
        let history = try decode(GoalHistory.self, #"{"history":[{"effectiveFrom":"2026-11-02","goals":{"kcalInGoal":2400,"stepGoal":8000}}]}"#)
        XCTAssertEqual(history.history.count, 1)
        XCTAssertEqual(history.history.first?.effectiveDay, DayKey("2026-11-02"))
        XCTAssertEqual(history.history.first?.goals.kcalInGoal, 2400)
        XCTAssertEqual(Endpoints.goalHistory().path, "/goal-history")
    }

    func testGoalHistoryFindsTheGoalsInForceOnADay() throws {
        let history = try decode(GoalHistory.self, #"{"history":[{"effectiveFrom":"2026-11-02","goals":{"kcalInGoal":2400}},{"effectiveFrom":"2026-12-10T08:00:00.000Z","goals":{"kcalInGoal":2250}},{"goals":{"kcalInGoal":1}}]}"#)
        XCTAssertEqual(history.history.count, 2)
        XCTAssertNil(history.goals(on: DayKey("2026-11-01")!))
        XCTAssertEqual(history.goals(on: DayKey("2026-11-02")!)?.kcalInGoal, 2400)
        XCTAssertEqual(history.goals(on: DayKey("2026-12-09")!)?.kcalInGoal, 2400)
        XCTAssertEqual(history.goals(on: DayKey("2026-12-10")!)?.kcalInGoal, 2250)
        XCTAssertEqual(history.goals(on: DayKey("2027-01-01")!)?.kcalInGoal, 2250)
    }

    func testHydrationGoalFromDocumentation() throws {
        XCTAssertEqual(try decode(HydrationGoal.self, #"{"goal":2.5}"#).goal, 2.5)
        XCTAssertEqual(Endpoints.hydrationGoal().path, "/hydration-goal")
        let request = try Endpoints.setHydrationGoal(liters: 3)
        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.path, "/hydration-goal")
        XCTAssertEqual(body(request), #"{"goal":3}"#)
        XCTAssertEqual(try decode(HydrationGoal.self, #"{"goal":3}"#).goal, 3)
    }

    func testGoalPlanPreviewBodyFromDocumentation() throws {
        let draft = GoalPlanDraft(goalType: .lose, targetWeightKg: 76, pace: .init(mode: .weekly, weeklyKg: 0.5), stepGoal: 9000,
                                  calorieMode: .auto,
                                  energyPlan: EnergyPlan(kcalInMode: "adaptive", macroMode: "floors", proteinFloor: 2, proteinFloorUnit: "g/kg", fatFloor: 70, fatFloorUnit: "g"))
        let request = try Endpoints.goalPlanPreview(draft)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/goal-plan/preview")
        XCTAssertEqual(body(request), #"{"calorieMode":"auto","energyPlan":{"fatFloor":70,"fatFloorUnit":"g","kcalInMode":"adaptive","macroMode":"floors","proteinFloor":2,"proteinFloorUnit":"g\/kg"},"goalType":"lose","pace":{"mode":"weekly","weeklyKg":0.5},"stepGoal":9000,"targetWeightKg":76}"#)
        XCTAssertEqual(body(try Endpoints.goalPlanPreview(GoalPlanDraft())), "{}")
    }

    func testGoalPlanDraftSendsEveryBlock() throws {
        let draft = GoalPlanDraft(body: .init(heightCm: 178, bodyFatPercent: 18), pace: .init(mode: .date, targetDate: DayKey("2027-03-01")),
                                  secondaryGoal: "muscle", calorieMode: .manual, manualKcalIn: 2100,
                                  macros: .init(macroGoalMode: "percent", proteinPct: 30, carbsPct: 40, fatPct: 30))
        XCTAssertEqual(body(try Endpoints.saveGoalPlan(draft)), #"{"body":{"bodyFatPercent":18,"heightCm":178},"calorieMode":"manual","macros":{"carbsPct":40,"fatPct":30,"macroGoalMode":"percent","proteinPct":30},"manualKcalIn":2100,"pace":{"mode":"date","targetDate":"2027-03-01"},"secondaryGoal":"muscle"}"#)
    }

    func testGoalPlanPreviewFromDocumentation() throws {
        let preview = try decode(GoalPlanPreview.self, #"{"today":"2026-12-16","canSave":true,"issues":{},"pace":{"weeklyKg":0.5,"dailyKcal":550,"etaDate":"2027-03-01","errors":[]},"plan":{"kcalInGoal":2140,"tdee":2690,"settingsPatch":{"kcalInGoal":2140,"proteinGoal":163,"fatGoal":70,"carbsGoal":221}},"save":{"profile":{"goalType":"lose","weeklyTargetKg":-0.5},"settings":{"kcalInGoal":2140}},"draft":{"goalType":"lose"}}"#)
        XCTAssertEqual(preview.today, "2026-12-16")
        XCTAssertEqual(preview.pace?.dailyKcal, 550)
        XCTAssertEqual(preview.pace?.etaDay, DayKey("2027-03-01"))
        XCTAssertEqual(preview.plan?.tdee, 2690)
        XCTAssertEqual(preview.plan?.kcalInGoal, 2140)
        XCTAssertEqual(preview.plan?.settingsPatch?.carbsGoal, 221)
        XCTAssertEqual(preview.save?.profile?.weeklyTargetKg, -0.5)
        XCTAssertEqual(preview.save?.settings?.kcalInGoal, 2140)
        XCTAssertTrue(preview.issueSubjects.isEmpty)
    }

    func testGoalPlanPreviewInvalidStillDecodes() throws {
        let preview = try decode(GoalPlanPreview.self, #"{"canSave":"false","issues":{"calories":"Apport trop bas","nap":null}}"#)
        XCTAssertFalse(preview.canSave)
        XCTAssertEqual(preview.issueSubjects, ["calories"])
        XCTAssertEqual(preview.issueMessages().map(\.subject), ["calories"])
    }

    func testGoalPlanSaveFromDocumentation() throws {
        let request = try Endpoints.saveGoalPlan(GoalPlanDraft(pace: .init(mode: .kcal, dailyKcal: 400), stepGoal: 10000))
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/goal-plan")
        XCTAssertEqual(body(request), #"{"pace":{"dailyKcal":400,"mode":"kcal"},"stepGoal":10000}"#)

        let result = try decode(GoalPlanSaveResult.self, #"{"profile":{"goalType":"lose","weeklyTargetKg":-0.36},"settings":{"kcalInGoal":2290,"stepGoal":10000},"pace":{},"plan":{}}"#)
        XCTAssertEqual(result.profile?.goalType, "lose")
        XCTAssertEqual(result.profile?.weeklyTargetKg, -0.36)
        XCTAssertEqual(result.settings?.kcalInGoal, 2290)
        XCTAssertEqual(result.settings?.stepGoal, 10000)
    }

    func testGoalPlanRefreshFromDocumentation() throws {
        let refresh = Endpoints.refreshGoalPlan()
        XCTAssertEqual(refresh.method, .post)
        XCTAssertEqual(refresh.path, "/goal-plan/refresh")
        XCTAssertEqual(refresh.query, [:])
        XCTAssertNil(refresh.body)
        XCTAssertEqual(Endpoints.refreshGoalPlan(dryRun: true).query, ["dryRun": "1"])

        let result = try decode(GoalPlanRefreshResult.self, #"{"changed":["kcalInGoal","proteinGoal","goalPlan"],"patch":{"kcalInGoal":2310},"applied":true,"settings":{}}"#)
        XCTAssertEqual(result.changed, ["kcalInGoal", "proteinGoal", "goalPlan"])
        XCTAssertEqual(result.patch?.kcalInGoal, 2310)
        XCTAssertEqual(result.applied, true)
        XCTAssertFalse(result.isUpToDate)
        XCTAssertTrue(try decode(GoalPlanRefreshResult.self, #"{"changed":[]}"#).isUpToDate)
    }
}
