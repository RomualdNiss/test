import XCTest
@testable import FadioFeatures

private let today = DayKey("2026-12-26")!
private let paris = TimeZone(identifier: "Europe/Paris")!

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

private func body(_ request: APIRequest?) -> String {
    String(data: request?.body ?? Data(), encoding: .utf8) ?? ""
}

/// Léa, 62 kg, 1,65 m, vise 57 kg : la réponse du serveur, chiffres vérifiés avec le vrai calcul.
private func preview(weekly: Double = 0.25, kcal: Double = 1_759, arrival: String = "2027-05-15",
                     warnings: String = "[]", canSave: Bool = true, issues: String = "{}") -> String {
    """
    {"canSave":\(canSave),"issues":\(issues),"pace":{"weeklyKg":\(weekly),"dailyKcal":275,"targetDate":"2027-05-14","minTargetKg":50.5,"errors":[],"warnings":[]},
     "plan":{"kcalInGoal":\(kcal),"tdee":2034,"bmr":1350,"tef":176,"effectiveWeeklyKg":\(weekly),"effectiveTargetDate":"\(arrival)","warnings":\(warnings),
      "energy":{"bmr":1350,"dailyMovement":203,"jobKcal":0,"gesturesKcal":203,"stepGoal":8000,"stepsKcal":198,"sessionsPerWeek":3,"kcalPerSession":250,"sessionsKcal":107,"activeKcal":305,"tef":176,"tdee":2034,"napKcal":null},
      "settingsPatch":{"kcalInGoal":\(kcal),"proteinGoal":99,"carbsGoal":222,"fatGoal":53}}}
    """
}

private func lea() -> OnboardingAnswers {
    var answers = OnboardingAnswers()
    answers.firstName = "Léa"
    answers.username = "lea_run"
    answers.goalType = .lose
    answers.sex = .female
    answers.birthDate = DayKey("1998-06-15")
    answers.heightCm = 165
    answers.weightKg = 62
    answers.job = .sedentary
    answers.sessionsPerWeek = 3
    answers.stepGoal = 8_000
    answers.targetWeightKg = 57
    answers.weeklyKg = 0.25
    return answers
}

final class PlanRulesTests: XCTestCase {
    func testMinimumTargetIsTheHealthyBMIRoundedUp() {
        XCTAssertEqual(PlanRules.minimumTargetKg(heightCm: 165), 50.5)
        XCTAssertEqual(PlanRules.minimumTargetKg(heightCm: 180), 60)
        XCTAssertNil(PlanRules.minimumTargetKg(heightCm: nil))
        XCTAssertFalse(PlanRules.hasRoomToLose(currentKg: 50, heightCm: 165))
        XCTAssertTrue(PlanRules.hasRoomToLose(currentKg: 62, heightCm: 165))
    }

    func testAgeCountsTheBirthday() {
        XCTAssertEqual(PlanRules.age(birthDate: DayKey("2008-12-26")!, today: today), 18)
        XCTAssertEqual(PlanRules.age(birthDate: DayKey("2008-12-27")!, today: today), 17)
        XCTAssertTrue(PlanRules.isMinor(birthDate: DayKey("2008-12-27"), today: today))
        XCTAssertFalse(PlanRules.isMinor(birthDate: nil, today: today))
        XCTAssertEqual(PlanRules.birthDateRange(today: today).upperBound, DayKey("2013-12-26"))
        XCTAssertEqual(PlanRules.birthDateRange(today: DayKey("2028-02-29")!).upperBound, DayKey("2015-02-28"))
    }

    func testTargetProblems() {
        func problem(_ goal: GoalType, _ target: Double) -> PlanRules.TargetProblem? {
            PlanRules.targetProblem(goal: goal, targetKg: target, currentKg: 62, heightCm: 165)
        }
        XCTAssertNil(problem(.lose, 57))
        XCTAssertEqual(problem(.lose, 62), .wrongSide)
        XCTAssertEqual(problem(.lose, 45), .tooLow(minimumKg: 50.5))
        XCTAssertEqual(problem(.gain, 61), .wrongSide)
        XCTAssertEqual(problem(.lose, 20), .outOfRange)
        XCTAssertNil(problem(.maintain, 45))
    }

    func testFastestPaceFollowsTheWeight() {
        XCTAssertEqual(PlanRules.maximumWeeklyKg(goal: .lose, currentKg: 85), 0.85, accuracy: 0.0001)
        XCTAssertEqual(PlanRules.maximumWeeklyKg(goal: .lose, currentKg: 62), 0.65, accuracy: 0.0001)
        XCTAssertEqual(PlanRules.maximumWeeklyKg(goal: .lose, currentKg: 130), 1)
        XCTAssertEqual(PlanRules.maximumWeeklyKg(goal: .gain, currentKg: 130), 0.5)
        // 5 kg à 0,85 kg par semaine : 42 jours, comme le serveur.
        XCTAssertEqual(PlanRules.earliestTargetDay(goal: .lose, targetKg: 80, currentKg: 85, today: today), today.adding(days: 42))
        XCTAssertNil(PlanRules.earliestTargetDay(goal: .maintain, targetKg: 80, currentKg: 85, today: today))
        XCTAssertNil(PlanRules.earliestTargetDay(goal: .lose, targetKg: 80, currentKg: nil, today: today))
    }

    func testHighTargetOnlyWarnsWhenGaining() {
        XCTAssertFalse(PlanRules.isHighTarget(goal: .gain, targetKg: 97, heightCm: 180))
        XCTAssertTrue(PlanRules.isHighTarget(goal: .gain, targetKg: 98, heightCm: 180))
        XCTAssertFalse(PlanRules.isHighTarget(goal: .lose, targetKg: 98, heightCm: 180))
        XCTAssertNil(PlanRules.targetProblem(goal: .gain, targetKg: 98, currentKg: 90, heightCm: 180), "on prévient, on ne bloque pas")
    }

    @MainActor
    func testEditorRefusesTooFastPacesAndDates() async {
        let model = GoalPlanEditorModel(profile: nil, today: today)
        model.form.goalType = .lose
        model.form.currentWeightKg = 85
        model.form.targetWeightKg = 80
        model.form.weeklyKg = 0.9
        XCTAssertEqual(model.issues[.weeklyKg], .tooFast)
        model.form.weeklyKg = 0.5
        XCTAssertNil(model.issues[.weeklyKg])
        model.form.paceMode = .date
        model.form.targetDate = today.adding(days: 41)
        XCTAssertEqual(model.issues[.targetDate], .dateTooSoon)
        model.form.targetDate = model.earliestTargetDay
        XCTAssertNil(model.issues[.targetDate])
    }

    @MainActor
    func testManualIntakeKeepsThePersonsFloor() async {
        let sender = StubSender()
        sender.respond("POST /goal-plan/preview", json: #"{"canSave":false,"issues":{"calories":"kcal-min"},"plan":{"kcalInGoal":1000,"tdee":2034,"minManualKcalIn":1215}}"#)
        let model = GoalPlanEditorModel(profile: nil, today: today)
        model.form.calorieMode = .manual
        model.form.manualKcalIn = 1_000
        XCTAssertFalse(model.isManualTooLow, "le plancher vient du serveur")
        await model.refreshPreview(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.minimumManualKcal, 1_250, "au pas de la roulette, jamais dessous")
        XCTAssertTrue(model.isManualTooLow)
        XCTAssertFalse(model.canSave)
        model.form.manualKcalIn = 1_250
        XCTAssertFalse(model.isManualTooLow)
    }

    func testStartingTargetStaysReasonable() {
        XCTAssertEqual(PlanRules.startingTargetKg(goal: .lose, currentKg: 62, heightCm: 165), 59)
        XCTAssertEqual(PlanRules.startingTargetKg(goal: .lose, currentKg: 51, heightCm: 165), 50.5)
        XCTAssertEqual(PlanRules.startingTargetKg(goal: .gain, currentKg: 60, heightCm: 165), 63)
    }

    func testTypedNumbers() {
        XCTAssertEqual(TypedNumber.tenths("62,5", in: 30...300), 62.5)
        XCTAssertEqual(TypedNumber.tenths(" 62.54 ", in: 30...300), 62.5)
        XCTAssertEqual(TypedNumber.whole("8\u{202F}000", in: 1_000...40_000), 8_000)
        for text in ["", "abc", "6,2,5", "29", "-60"] { XCTAssertNil(TypedNumber.tenths(text, in: 30...300), text) }
        XCTAssertNil(TypedNumber.whole("999999999999999999999", in: 0...10))
    }

    func testTenthsWheelNeverDrifts() {
        var wheel = TenthsWheel(value: 62.3, range: 30...300)
        XCTAssertEqual(wheel.value, 62.3)
        wheel.select(tenth: 9)
        XCTAssertEqual(wheel.value, 62.9)
        wheel.select(wholeIndex: 0)
        XCTAssertEqual(wheel.value, 30.9)
        XCTAssertEqual(TenthsWheel(value: 500, range: 30...300).value, 300)
    }

    func testUsernames() {
        XCTAssertTrue(UsernameRules.isValid("lea_run"))
        for name in ["le", "lea.run", "Lea", "léa", String(repeating: "a", count: 21)] { XCTAssertFalse(UsernameRules.isValid(name), name) }
        XCTAssertEqual(UsernameRules.normalized("Léa Run-42!"), "lea_run_42")
        XCTAssertEqual(UsernameRules.normalized("Cœur"), "coeur")
        XCTAssertEqual(UsernameRules.suggestion(firstName: "Léa "), "lea")
        XCTAssertEqual(UsernameRules.suggestion(firstName: "Jo"), "jo_")
        XCTAssertEqual(UsernameRules.suggestion(firstName: "Léa", number: 42), "lea42")
        XCTAssertEqual(UsernameRules.suggestion(firstName: "李"), "")
        XCTAssertEqual(UsernameRules.suggestion(firstName: String(repeating: "a", count: 40), number: 123).count, 20)
    }

    func testStepAverageLeavesTodayOut() {
        let steps: [DayKey: Double] = [today: 200, today.adding(days: -1): 8_100, today.adding(days: -2): 7_700, today.adding(days: -3): 7_860]
        XCTAssertEqual(StepAverage.compute(steps, today: today), 7_900)
        XCTAssertNil(StepAverage.compute([today: 9_000, today.adding(days: -1): 8_000], today: today))
    }
}

final class PlanFiguresTests: XCTestCase {
    func testBreakdownAddsUpToTheSpending() throws {
        let result = try decode(GoalPlanPreview.self, preview())
        let breakdown = try XCTUnwrap(PlanBreakdown(result.plan))
        XCTAssertEqual(breakdown.lines.map(\.term), [.rest, .gestures, .steps(8_000), .sessions(perWeek: 3, kcalEach: 250), .digestion])
        XCTAssertEqual(breakdown.lines.map(\.kcal).reduce(0, +), breakdown.spent)
        XCTAssertEqual(breakdown.gap, -275)
        XCTAssertEqual(breakdown.weeklyKg, 0.25)
        XCTAssertEqual(result.arrival, DayKey("2027-05-15"), "la date que donne vraiment l'apport")
        XCTAssertEqual(result.pace?.etaDay, DayKey("2027-05-14"))
    }

    func testOlderServersAndEasyPlansStillReadWell() throws {
        let old = try decode(GoalPlanPreview.self, #"{"canSave":true,"plan":{"kcalInGoal":2000,"tdee":2300,"tef":200,"energy":{"bmr":1500,"dailyMovement":150,"stepsKcal":300,"stepGoal":9000,"sessionsKcal":150,"sessionsPerWeek":2.5,"kcalPerSession":420}}}"#)
        XCTAssertEqual(PlanBreakdown(old.plan)?.lines.map(\.term), [.rest, .job, .steps(9_000), .sessions(perWeek: 2.5, kcalEach: 420), .digestion])
        let easy = try decode(GoalPlanPreview.self, #"{"canSave":true,"plan":{"kcalInGoal":2000,"tdee":2300,"energy":{"bmr":1500,"napKcal":800,"stepsKcal":0}}}"#)
        XCTAssertEqual(PlanBreakdown(easy.plan)?.lines.map(\.term), [.rest, .activity])
        let bare = try decode(GoalPlanPreview.self, #"{"canSave":true,"plan":{"kcalInGoal":2000,"tdee":2300}}"#)
        XCTAssertEqual(PlanBreakdown(bare.plan)?.lines, [])
    }

    func testProblemsNeverShowRawCodes() throws {
        let refused = try decode(GoalPlanPreview.self, #"{"canSave":false,"issues":{"pace":["target-too-low"],"plan":"no-plan","energy":""}}"#)
        XCTAssertEqual(refused.problems, [.targetTooLow])
        let unknown = try decode(GoalPlanPreview.self, #"{"canSave":false,"issues":{"x":"brand-new-code"}}"#)
        XCTAssertEqual(unknown.problems, [.other])
    }

    @MainActor
    func testPaceCardsLeaveOutWhatIsTooFast() async throws {
        let model = PaceOffersModel()
        await model.load(paces: PlanRules.paces, draft: { lea().draft(weekly: $0) }) { draft in
            let isEasy = draft.pace?.weeklyKg == 0.25
            return try decode(GoalPlanPreview.self, isEasy ? preview() : preview(weekly: 0.5, kcal: 1_215, warnings: #"["kcal-floor"]"#))
        }
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.offers.map(\.weeklyKg), [0.25])
        XCTAssertEqual(model.offers.first?.kcalIn, 1_759)
        XCTAssertTrue(model.hidesTooFast)
        XCTAssertNil(model.problem)
    }

    @MainActor
    func testNoPaceSaysWhy() async throws {
        let model = PaceOffersModel()
        await model.load(paces: PlanRules.paces, draft: { lea().draft(weekly: $0) }) { _ in
            try decode(GoalPlanPreview.self, #"{"canSave":false,"issues":{"pace":["lose-minor"]}}"#)
        }
        XCTAssertTrue(model.offers.isEmpty)
        XCTAssertFalse(model.hidesTooFast)
        XCTAssertEqual(model.problem, .loseMinor)
        await model.load(paces: PlanRules.paces, draft: { _ in nil }) { _ in throw APIError(kind: .transport) }
        XCTAssertEqual(model.state, .idle)
    }
}

final class OnboardingTests: XCTestCase {
    func testNothingIsAnsweredInAdvance() {
        let answers = OnboardingAnswers()
        for step in OnboardingAnswers.Step.allCases where step != .health { XCTAssertFalse(answers.isAnswered(step, today: today), step.rawValue) }
        XCTAssertNil(answers.draft())
        XCTAssertTrue(lea().isAnswered(.plan, today: today))
    }

    func testPathFollowsTheGoal() {
        var answers = lea()
        XCTAssertEqual(answers.path(healthAvailable: true).count, 12)
        XCTAssertFalse(answers.path(healthAvailable: false).contains(.health))
        answers.goalType = .maintain
        XCTAssertFalse(answers.path(healthAvailable: true).contains(.target))
        XCTAssertNil(answers.targetWeightKg)
        XCTAssertNotNil(answers.draft(), "rester en forme n'a besoin ni de cible ni de rythme")
    }

    func testDraftIsCalculatedNeverTheFactoryIntake() throws {
        let request = try Endpoints.goalPlanPreview(try XCTUnwrap(lea().draft()))
        XCTAssertEqual(body(request), #"{"body":{"activityLevel":"sedentary","birthDate":"1998-06-15","currentWeightKg":62,"heightCm":165,"sex":"female","trainingDaysPerWeek":3},"calorieMode":"auto","energyPlan":{"macroMode":"suggested"},"goalType":"lose","pace":{"mode":"weekly","weeklyKg":0.25},"stepGoal":8000,"targetWeightKg":57}"#)
    }

    func testGuardRails() {
        var answers = lea()
        answers.targetWeightKg = 45
        XCTAssertFalse(answers.isAnswered(.target, today: today))
        XCTAssertNil(answers.draft())
        answers = lea()
        answers.weightKg = 56
        XCTAssertNil(answers.targetWeightKg, "la cible n'est plus du bon côté : elle se redemande")
        answers = lea()
        answers.birthDate = DayKey("2010-01-01")
        XCTAssertTrue(answers.isTooYoungToLose(today: today))
        XCTAssertFalse(answers.isAnswered(.birthDate, today: today))
        answers.goalType = .gain
        XCTAssertTrue(answers.isAnswered(.birthDate, today: today))
    }

    func testHealthFillsOnlyWhatIsMissing() {
        var answers = OnboardingAnswers()
        answers.sex = .male
        answers.apply(HealthProfile(sex: .female, birthDate: DayKey("1998-06-15"), heightCm: 164.6, weightKg: 62.04, averageSteps: 7_900), today: today)
        XCTAssertEqual(answers.sex, .male)
        XCTAssertEqual(answers.heightCm, 165)
        XCTAssertEqual(answers.weightKg, 62)
        XCTAssertEqual(answers.stepGoal, 7_900)
        XCTAssertEqual(answers.fromHealth, [.birthDate, .height, .weight, .steps])
        answers.heightCm = 166
        XCTAssertFalse(answers.fromHealth.contains(.height), "corrigé à la main")
    }

    func testPrefillNeverShowsANameTakenFromTheEmail() throws {
        var fresh = OnboardingAnswers()
        fresh.prefill(from: try decode(UserProfile.self, #"{"id":"u1","displayName":"lea.martin98","username":"lea_martin98"}"#), appleFirstName: "Léa")
        XCTAssertEqual(fresh.firstName, "Léa")
        XCTAssertEqual(fresh.username, "")
        var resumed = OnboardingAnswers()
        resumed.prefill(from: try decode(UserProfile.self, #"{"id":"u1","firstName":"Léa","username":"lea_run","currentWeightKg":62,"currentWeightSource":"journal"}"#))
        XCTAssertEqual(resumed.username, "lea_run")
        XCTAssertTrue(resumed.weightFollowsJournal)
        XCTAssertNil(resumed.profilePatch.currentWeightKg)
    }

    @MainActor
    func testUsernameFollowsTheNameUntilTyped() async {
        let sender = StubSender()
        let reader = FadioContext.stub(sender).reader
        let model = OnboardingModel(today: today, healthAvailable: true, randomNumber: { 42 })
        model.setFirstName("Léa")
        XCTAssertEqual(model.answers.username, "lea")
        await model.checkUsername(using: reader)
        XCTAssertEqual(model.usernameState, .unknown, "un serveur sans cette question ne bloque pas")
        XCTAssertTrue(model.canContinue)
        sender.respond("GET /users/username-availability", json: #"{"username":"lea","available":true}"#)
        await model.checkUsername(using: reader)
        XCTAssertEqual(model.usernameState, .available)
        model.setUsername("Léa Run")
        model.setFirstName("Léana")
        XCTAssertEqual(model.answers.username, "lea_run")
        sender.respond("GET /users/username-availability", json: #"{"username":"lea_run","available":false}"#)
        await model.checkUsername(using: reader)
        XCTAssertEqual(model.usernameState, .taken)
        XCTAssertFalse(model.canContinue)
    }

    @MainActor
    func testTakenUsernameStaysOnTheFirstQuestion() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me", status: 409, json: #"{"error":"username-already-taken"}"#)
        let model = OnboardingModel(today: today, healthAvailable: false)
        model.setFirstName("Léa")
        await model.saveName(using: FadioContext.stub(sender).reader, timeZone: paris, language: "fr")
        XCTAssertEqual(model.step, .name)
        XCTAssertEqual(model.usernameState, .taken)
        XCTAssertNil(model.error)
        sender.respond("PATCH /users/me", json: #"{"id":"u1"}"#)
        model.setUsername("lea_run")
        await model.saveName(using: FadioContext.stub(sender).reader, timeZone: paris, language: "fr")
        XCTAssertEqual(model.step, .goal)
        XCTAssertEqual(body(sender.requests.last), #"{"displayName":"Léa","firstName":"Léa","language":"fr","timezone":"Europe\/Paris","username":"lea_run"}"#)
    }

    @MainActor
    func testFinishSavesThePlanThenTheProfileThenTheWeighIn() async throws {
        let sender = StubSender()
        sender.respond("POST /goal-plan/preview", json: preview())
        let reader = FadioContext.stub(sender).reader
        let model = OnboardingModel(today: today, healthAvailable: false)
        model.answers = lea()
        await model.loadPaces(using: reader)
        XCTAssertEqual(model.answers.weeklyKg, 0.25)
        while model.step != .plan { model.advance() }
        XCTAssertFalse(model.canContinue, "le plan n'est pas encore calculé")
        await model.loadPlan(using: reader)
        XCTAssertTrue(model.canContinue)

        var logged: [APIRequest] = []
        let offline = await model.finish(using: reader) { logged.append($0) }
        XCTAssertFalse(offline)
        XCTAssertNotNil(model.error)
        XCTAssertTrue(logged.isEmpty, "pas de pesée tant que l'inscription n'est pas finie")

        sender.respond("POST /goal-plan", json: "{}")
        sender.respond("POST /onboarding/complete", json: "{}")
        let saved = await model.finish(using: reader) { logged.append($0) }
        XCTAssertTrue(saved)
        XCTAssertEqual(sender.requests.suffix(2).map(\.path), ["/goal-plan", "/onboarding/complete"])
        XCTAssertEqual(logged.map(\.path), ["/quick-entry/log"])
        XCTAssertTrue(body(logged.first).contains(#""weight":62"#))
    }

    @MainActor
    func testSwitchingToMaintainLeavesTheTargetScreen() async {
        let model = OnboardingModel(today: today, healthAvailable: false)
        model.answers = lea()
        while model.step != .target { model.advance() }
        model.switchToMaintain()
        XCTAssertEqual(model.step, .plan)
        model.back()
        XCTAssertEqual(model.step, .steps)
        XCTAssertEqual(model.answers.goalType, .maintain)
    }

    /// La démo sert de vitrine aux captures : ses chiffres doivent aussi s'additionner.
    @MainActor
    func testDemoPreviewAddsUp() async throws {
        let reader = DemoServer.context(now: Date(timeIntervalSince1970: 1_798_300_000), timeZone: paris).reader
        for pace in PlanRules.paces {
            let result: GoalPlanPreview = try await reader.fetchLive(Endpoints.goalPlanPreview(try XCTUnwrap(lea().draft(weekly: pace))))
            let breakdown = try XCTUnwrap(PlanBreakdown(result.plan))
            XCTAssertEqual(breakdown.lines.map(\.kcal).reduce(0, +), breakdown.spent)
            XCTAssertEqual(breakdown.gap, -(pace * 1_100).rounded())
            XCTAssertTrue(result.canSave)
        }
    }
}
