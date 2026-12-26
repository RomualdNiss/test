import XCTest
@testable import FadioFeatures

private func profile(_ json: String) -> UserProfile {
    try! JSONCoding.decoder.decode(UserProfile.self, from: Data(json.utf8))
}

private func body(_ request: APIRequest?) -> String {
    String(data: request?.body ?? Data(), encoding: .utf8) ?? ""
}

private let sampleProfile = profile(#"""
{"id":"u1","displayName":"Romu","username":"romu","sex":"male","birthDate":"1990-05-04","heightCm":180,
 "currentWeightKg":82.4,"goalType":"lose","targetWeightKg":76,"weeklyTargetKg":-0.5,"activityLevel":"moderate",
 "trainingDaysPerWeek":3,"timezone":"Europe/Paris","units":"metric","socialVisibility":"friends"}
"""#)

final class ProfileEditorTests: XCTestCase {
    @MainActor
    func testUntouchedFormHasNothingToSave() async {
        let model = ProfileEditorModel(profile: sampleProfile)
        XCTAssertFalse(model.hasChanges)
        XCTAssertTrue(model.patch.isEmpty)
        XCTAssertFalse(model.canSave)
    }

    @MainActor
    func testPatchHoldsOnlyChangedFields() async throws {
        let model = ProfileEditorModel(profile: sampleProfile)
        model.form.displayName = "  Romuald "
        model.form.heightCm = 181
        model.form.heightCm = 180.01 // même valeur à l'affichage : pas de changement
        model.form.timezone = "America/Montreal"
        let json = String(data: try JSONCoding.encoder.encode(model.patch), encoding: .utf8)
        XCTAssertEqual(json, #"{"displayName":"Romuald","timezone":"America\/Montreal"}"#)
        XCTAssertFalse(model.touchesBody)
    }

    @MainActor
    func testWeightFollowingTheJournalIsNeverSent() async {
        let model = ProfileEditorModel(profile: profile(#"{"id":"u1","currentWeightKg":82,"currentWeightSource":"journal","timezone":"Europe/Paris"}"#))
        XCTAssertTrue(model.weightFollowsJournal)
        model.form.currentWeightKg = 500
        XCTAssertNil(model.patch.currentWeightKg)
        XCTAssertNil(model.issues[.currentWeightKg])
    }

    @MainActor
    func testValidation() async {
        let model = ProfileEditorModel(profile: sampleProfile)
        model.form.username = "a b"
        model.form.heightCm = 20
        model.form.bodyFatPercent = 90
        model.form.timezone = "Mars/Olympus"
        model.form.bio = String(repeating: "x", count: 300)
        XCTAssertEqual(model.issues[.username], .invalidUsername)
        XCTAssertEqual(model.issues[.heightCm], .outOfRange)
        XCTAssertEqual(model.issues[.bodyFatPercent], .outOfRange)
        XCTAssertEqual(model.issues[.timezone], .unknownTimeZone)
        XCTAssertEqual(model.issues[.bio], .tooLong)
        XCTAssertFalse(model.canSave)
        XCTAssertTrue(ProfileEditorModel.isValidUsername("Romu_42"))
        XCTAssertFalse(ProfileEditorModel.isValidUsername("romu.42"), "le serveur refuse le point")
        XCTAssertFalse(ProfileEditorModel.isValidUsername("ro"))
        XCTAssertFalse(ProfileEditorModel.isValidUsername("rômu"))
    }

    @MainActor
    func testBodyChangeSavesThenAsksThePlanToFollow() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me", json: #"{"id":"u1"}"#)
        sender.respond("POST /goal-plan/refresh", json: #"{"changed":["kcalInGoal"]}"#)
        let model = ProfileEditorModel(profile: sampleProfile)
        model.form.activityLevel = .active
        XCTAssertTrue(model.touchesBody)

        let outcome = await model.save(using: FadioContext.stub(sender).reader)

        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(sender.requests.map { "\($0.method.rawValue) \($0.path)" }, ["PATCH /users/me", "POST /goal-plan/refresh"])
        XCTAssertEqual(body(sender.requests.first), #"{"activityLevel":"active"}"#)
        XCTAssertTrue(model.planRefreshed)
        XCTAssertFalse(model.hasChanges, "le formulaire enregistré devient la référence")
    }

    @MainActor
    func testServerFieldErrorsLandOnTheirField() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me", status: 400,
                       json: #"{"error":"validation","fieldErrors":[{"field":"username","reason":"taken"}],"requestId":"r1"}"#)
        let model = ProfileEditorModel(profile: sampleProfile)
        model.form.username = "someone"
        let outcome = await model.save(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(model.serverError(for: .username), "taken")
        XCTAssertEqual(model.serverErrors.error?.kind, .validation)
        XCTAssertTrue(model.hasChanges, "rien n'est perdu après un refus")
        XCTAssertEqual(sender.requests.count, 1, "pas de rafraîchissement du plan après un échec")
    }
}

final class GoalPlanEditorTests: XCTestCase {
    private let today = DayKey("2026-12-17")!

    /// Un rythme choisi sur le site (0,3 kg) garde sa ligne ; un rythme de la liste ne la double pas.
    @MainActor
    func testPaceOptionsKeepTheCurrentPace() async {
        XCTAssertEqual(GoalPlanEditorModel.paceOptions(including: 0.3), [0.25, 0.3, 0.5])
        XCTAssertEqual(GoalPlanEditorModel.paceOptions(including: 0.5), [0.25, 0.5])
    }

    @MainActor
    func testPrefillFromProfileAndDraft() async throws {
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        XCTAssertEqual(model.form.goalType, .lose)
        XCTAssertEqual(model.form.targetWeightKg, 76)
        XCTAssertEqual(model.form.weeklyKg, 0.5)
        let json = String(data: try JSONCoding.encoder.encode(model.draft), encoding: .utf8)
        XCTAssertEqual(json, #"{"calorieMode":"auto","goalType":"lose","pace":{"mode":"weekly","weeklyKg":0.5},"stepGoal":8000,"targetWeightKg":76}"#)
    }

    @MainActor
    func testMaintainSendsNoTargetNorPaceAndManualSendsKcal() async throws {
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        model.form.goalType = .maintain
        model.form.calorieMode = .manual
        model.form.manualKcalIn = 2300
        let json = String(data: try JSONCoding.encoder.encode(model.draft), encoding: .utf8)
        XCTAssertEqual(json, #"{"calorieMode":"manual","goalType":"maintain","manualKcalIn":2300,"stepGoal":8000}"#)
    }

    @MainActor
    func testDatePaceAndIssues() async {
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        model.form.paceMode = .date
        model.form.targetDate = nil
        XCTAssertEqual(model.issues[.targetDate], .outOfRange)
        model.form.targetDate = DayKey("2026-12-01")
        XCTAssertEqual(model.issues[.targetDate], .dateInPast)
        model.form.targetDate = DayKey("2027-06-01")
        XCTAssertNil(model.issues[.targetDate])
        XCTAssertEqual(model.draft.pace, .init(mode: .date, targetDate: DayKey("2027-06-01")))

        model.form.targetWeightKg = 90 // perdre vers plus lourd
        XCTAssertEqual(model.issues[.targetWeightKg], .targetWrongSide)
        model.goalTypeChanged()
        XCTAssertEqual(model.form.targetWeightKg, 78)
        XCTAssertNil(model.issues[.targetWeightKg])

        model.form.calorieMode = .manual
        model.form.manualKcalIn = 500
        XCTAssertEqual(model.issues[.manualKcalIn], .outOfRange)
    }

    @MainActor
    func testLoadTakesSavedStepsAndManualCalories() async {
        let sender = StubSender()
        sender.respond("GET /settings", json: #"{"stepGoal":10000,"autoKcalGoal":false,"kcalInGoal":2150}"#)
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        await model.load(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.form.stepGoal, 10000)
        XCTAssertEqual(model.form.calorieMode, .manual)
        XCTAssertEqual(model.form.manualKcalIn, 2150)
        XCTAssertFalse(model.hasChanges)
    }

    /// Le corps et l'activité partent avec le plan, et seulement ce qui a changé.
    @MainActor
    func testBodyChangesGoWithThePlan() async throws {
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        XCTAssertNil(model.draft.body)
        model.form.activityLevel = .sedentary
        model.form.sessionsPerWeek = 4
        XCTAssertEqual(model.draft.body, .init(activityLevel: .sedentary, trainingDaysPerWeek: 4))
        XCTAssertEqual(model.draft(weekly: 0.25)?.pace?.weeklyKg, 0.25)
        XCTAssertEqual(model.draft(weekly: 0.25)?.body, model.draft.body)

        let weighed = GoalPlanEditorModel(profile: profile(#"{"id":"u1","currentWeightKg":82,"currentWeightSource":"journal"}"#), today: today)
        weighed.form.currentWeightKg = 80
        XCTAssertTrue(weighed.weightFollowsJournal)
        XCTAssertNil(weighed.draft.body)
    }

    @MainActor
    func testGuardRailsBlockTheSave() async {
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        XCTAssertEqual(model.minimumTargetKg, 60)
        model.form.targetWeightKg = 59.5
        XCTAssertEqual(model.issues[.targetWeightKg], .targetTooLow)
        XCTAssertNil(model.draft(weekly: 0.25), "pas de carte de rythme vers un poids refusé")
        model.form.targetWeightKg = 60
        XCTAssertNil(model.issues[.targetWeightKg])
        model.form.birthDate = DayKey("2010-01-01")
        XCTAssertEqual(model.issues[.goalType], .tooYoungToLose)
        model.form.goalType = .maintain
        XCTAssertTrue(model.issues.isEmpty)
    }

    /// Un compte créé par l'ancienne inscription : 3 200 kcal, aucune macro. Le vrai plan est proposé.
    @MainActor
    func testNeverPlannedAccountGetsARealPlan() async {
        let sender = StubSender()
        sender.respond("GET /settings", json: #"{"stepGoal":8000,"autoKcalGoal":false,"kcalInGoal":3200,"proteinGoal":0,"carbsGoal":0,"fatGoal":0}"#)
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        await model.load(using: FadioContext.stub(sender).reader)
        XCTAssertTrue(model.neverPlanned)
        XCTAssertTrue(model.hasChanges)
        XCTAssertEqual(model.draft.calorieMode, .auto)
        XCTAssertEqual(model.draft.energyPlan?.macroMode, "suggested")
    }

    @MainActor
    func testSuggestedMacrosToggleIsSentOnlyWhenChanged() async {
        let sender = StubSender()
        sender.respond("GET /settings", json: #"{"autoKcalGoal":true,"kcalInGoal":2100,"goalPlan":{"macroMode":"suggested"}}"#)
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        await model.load(using: FadioContext.stub(sender).reader)
        XCTAssertTrue(model.form.suggestedMacros)
        XCTAssertNil(model.draft.energyPlan)
        model.form.suggestedMacros = false
        XCTAssertEqual(model.draft.energyPlan?.macroMode, "")
    }

    @MainActor
    func testPreviewOfflineThenSave() async {
        let offline = StubSender()
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        await model.refreshPreview(using: FadioContext.stub(offline).reader)
        XCTAssertEqual(model.preview, .offline)
        XCTAssertFalse(model.canSave)

        let sender = StubSender()
        sender.respond("POST /goal-plan/preview", json: #"{"canSave":true,"plan":{"kcalInGoal":2100}}"#)
        sender.respond("POST /goal-plan", json: #"{"settings":{"kcalInGoal":2100}}"#)
        let reader = FadioContext.stub(sender).reader
        await model.refreshPreview(using: reader)
        guard case .loaded(let preview) = model.preview else { return XCTFail("aperçu attendu") }
        XCTAssertEqual(preview.plan?.kcalInGoal, 2100)
        XCTAssertTrue(model.canSave)
        let saved = await model.save(using: reader)
        XCTAssertTrue(saved)
        XCTAssertEqual(model.lastSaved?.settings?.kcalInGoal, 2100)
        XCTAssertEqual(sender.requests.last?.path, "/goal-plan")
        XCTAssertNotNil(sender.requests.last?.idempotencyKey)
    }

    @MainActor
    func testPreviewIsSkippedWhileFormIsInvalid() async {
        let sender = StubSender()
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        model.form.stepGoal = -5
        await model.refreshPreview(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.preview, .idle)
        XCTAssertTrue(sender.requests.isEmpty)
    }

    @MainActor
    func testRefreshDryRunThenApply() async {
        let sender = StubSender()
        sender.respond("POST /goal-plan/refresh", json: #"{"changed":["kcalInGoal"],"patch":{"kcalInGoal":1950},"applied":false}"#)
        let model = GoalPlanEditorModel(profile: sampleProfile, today: today)
        let reader = FadioContext.stub(sender).reader
        await model.checkRefresh(using: reader)
        guard case .proposal(let proposal) = model.refresh else { return XCTFail("proposition attendue") }
        XCTAssertEqual(proposal.patch?.kcalInGoal, 1950)
        XCTAssertEqual(sender.requests.last?.query["dryRun"], "1")
        await model.applyRefresh(using: reader)
        XCTAssertNil(sender.requests.last?.query["dryRun"])
        if case .applied = model.refresh {} else { XCTFail("appliqué attendu") }
    }
}

final class OpenAIKeyTests: XCTestCase {
    @MainActor
    func testLoadKeepsOnlyThePresenceOfTheKey() async {
        let secret = "sk-test-0123456789abcdefghijkl"
        let sender = StubSender()
        sender.respond("GET /users/me/private", json: #"{"openaiApiKey":"\#(secret)"}"#)
        let model = OpenAIKeyModel()
        await model.load(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.status, .saved)
        XCTAssertFalse(String(describing: Mirror(reflecting: model).children.map(\.value)).contains(secret))
        XCTAssertEqual(model.input, "")
    }

    @MainActor
    func testPrivateDataIsNeverCachedOnDisk() async {
        let sender = StubSender()
        sender.respond("GET /users/me/private", json: #"{"openaiApiKey":"sk-x"}"#)
        let context = FadioContext.stub(sender)
        await OpenAIKeyModel().load(using: context.reader)
        let cached: Fresh<PrivateData>? = context.reader.cached(Endpoints.privateData())
        XCTAssertNil(cached)
    }

    @MainActor
    func testValidationAndSaveForgetsTheInput() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me/private", json: #"{"ok":true}"#)
        let model = OpenAIKeyModel()
        XCTAssertEqual(model.issue, .empty)
        model.input = "sk-abc def"
        XCTAssertEqual(model.issue, .containsSpaces)
        model.input = "sk-short"
        XCTAssertEqual(model.issue, .tooShort)
        model.input = "  key-without-the-usual-prefix-123  "
        XCTAssertNil(model.issue)
        XCTAssertTrue(model.looksUnusual)
        model.input = " sk-proj-0123456789abcdefghij \n"
        XCTAssertFalse(model.looksUnusual)

        let ok = await model.save(using: FadioContext.stub(sender).reader)

        XCTAssertTrue(ok)
        XCTAssertEqual(model.status, .saved)
        XCTAssertEqual(model.input, "")
        XCTAssertEqual(body(sender.requests.first), #"{"openaiApiKey":"sk-proj-0123456789abcdefghij"}"#)
    }

    @MainActor
    func testRemoveSendsAnEmptyKey() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me/private", json: #"{"ok":true}"#)
        let model = OpenAIKeyModel()
        await model.remove(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.status, .none)
        XCTAssertEqual(body(sender.requests.first), #"{"openaiApiKey":""}"#)
    }

    @MainActor
    func testFailureKeepsTheInputForAnotherTry() async {
        let model = OpenAIKeyModel()
        model.input = "sk-proj-0123456789abcdefghij"
        let ok = await model.save(using: FadioContext.stub(StubSender()).reader)
        XCTAssertFalse(ok)
        XCTAssertEqual(model.errors.error?.kind, .transport)
        XCTAssertEqual(model.input, "sk-proj-0123456789abcdefghij")
        model.forgetInput()
        XCTAssertEqual(model.input, "")
    }
}

final class PreferencesTests: XCTestCase {
    @MainActor
    func testHydrationIsRoundedClampedAndQueued() async {
        let sender = StubSender()
        sender.respond("GET /hydration-goal", json: #"{"goal":2}"#)
        let writer = RecordingWriter()
        let context = FadioContext.stub(sender, writer: writer)
        let model = PreferencesModel(profile: sampleProfile)
        await model.load(using: context.reader)
        XCTAssertEqual(model.hydrationLiters, 2)

        await model.setHydration(2.6, writer: writer)
        XCTAssertEqual(model.hydrationLiters, 2.5)
        await model.setHydration(2.5, writer: writer) // inchangé : rien en file
        XCTAssertEqual(writer.writes.count, 1)
        XCTAssertEqual(writer.writes.first?.request.path, "/hydration-goal")
        XCTAssertEqual(writer.writes.first?.label, "settings.queue.hydration")
        XCTAssertEqual(PreferencesModel.clampedHydration(40), 6)
        XCTAssertEqual(PreferencesModel.clampedHydration(0), 0.5)
    }

    @MainActor
    func testFailedQueueRollsBack() async {
        let writer = RecordingWriter()
        writer.failure = APIError(kind: .notSignedIn)
        let model = PreferencesModel(profile: sampleProfile)
        await model.setUnits(.imperial, writer: writer)
        XCTAssertEqual(model.units, .metric)
        XCTAssertEqual(model.lastError?.kind, .notSignedIn)

        writer.failure = nil
        await model.setUnits(.imperial, writer: writer)
        XCTAssertEqual(model.units, .imperial)
        XCTAssertEqual(body(writer.writes.first?.request), #"{"units":"imperial"}"#)
    }
}

final class IntegrationsTests: XCTestCase {
    @MainActor
    func testThirdPartyProvidersOnlyWhenAnnounced() async {
        let sender = StubSender()
        sender.respond("GET /integrations", json: #"{"providers":{"appleHealth":{"connected":true,"bridge":{"active":true,"tokenHint":"a1b2c3"}},"garmin":{"connected":false}}}"#)
        sender.respond("GET /mcp/connections", json: #"{"connections":[{"id":"c1","clientName":"ChatGPT","scopes":"read write"},{"id":"c2"}]}"#)
        let model = IntegrationsModel()
        await model.load(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.thirdPartyProviders, [.garmin])
        XCTAssertEqual(model.appleHealthBridge?.tokenHint, "a1b2c3")
        XCTAssertEqual(model.connections.value?.map(\.id), ["c1", "c2"])
    }

    @MainActor
    func testAvailabilityOfLinkableProviders() async {
        let sender = StubSender()
        sender.respond("GET /integrations", json: #"{"providers":{"appleHealth":{"connected":true},"garmin":{"connected":false,"configured":false}}}"#)
        let model = IntegrationsModel()
        XCTAssertEqual(model.availability(of: .garmin), .unknown, "état du serveur pas encore lu")
        await model.loadStatus(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(IntegrationsModel.linkableProviders, [.garmin, .myFitnessPal])
        XCTAssertEqual(model.availability(of: .garmin), .soon, "annoncé sans ses accès")
        XCTAssertEqual(model.availability(of: .myFitnessPal), .soon, "non annoncé : bientôt, pas « à connecter »")

        let configured = StubSender()
        configured.respond("GET /integrations", json: #"{"providers":{"garmin":{"connected":true,"configured":false},"myFitnessPal":{"connected":false}}}"#)
        await model.loadStatus(using: FadioContext.stub(configured).reader)
        XCTAssertEqual(model.availability(of: .garmin), .connected)
        XCTAssertEqual(model.availability(of: .myFitnessPal), .notConnected)
        XCTAssertEqual(IntegrationsSection(provider: .garmin)?.provider, .garmin)
        XCTAssertNil(IntegrationsSection(provider: .appleHealth))
    }

    @MainActor
    func testRevokeRemovesTheConnection() async {
        let sender = StubSender()
        sender.respond("GET /mcp/connections", json: #"[{"id":"c1"},{"id":"c2"}]"#)
        sender.respond("DELETE /mcp/connections", json: #"{"ok":true}"#)
        let reader = FadioContext.stub(sender).reader
        let model = IntegrationsModel()
        await model.loadConnections(using: reader)
        await model.revoke(model.connections.value![0], using: reader)
        XCTAssertEqual(model.connections.value?.map(\.id), ["c2"])
        XCTAssertEqual(body(sender.requests.last), #"{"id":"c1"}"#)
    }

    @MainActor
    func testBridgeTokenIsShownOnceThenForgotten() async {
        let sender = StubSender()
        sender.respond("POST /integrations/apple-health/bridge-token",
                       json: #"{"ok":true,"token":"ftah_secret","webhookUrl":"https://fittrack.pixelprestige.fr/api/v2/integrations/apple-health/ingest"}"#)
        let model = IntegrationsModel()
        await model.createBridgeToken(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(model.revealedBridgeToken, "ftah_secret")
        XCTAssertNotNil(model.revealedWebhookURL)
        model.forgetBridgeToken()
        XCTAssertNil(model.revealedBridgeToken)
    }

    @MainActor
    func testConnectReturnsTheAuthorizationPage() async {
        let sender = StubSender()
        sender.respond("POST /integrations/garmin/connect", json: #"{"authUrl":"https://connect.garmin.com/oauth?x=1"}"#)
        let model = IntegrationsModel()
        let url = await model.connect(.garmin, using: FadioContext.stub(sender).reader)
        XCTAssertEqual(url?.host, "connect.garmin.com")
    }
}

final class DataModelTests: XCTestCase {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("fadio-tests-\(UUID().uuidString)", isDirectory: true)
    }

    func testFileChecks() {
        XCTAssertEqual(DataModel.check(Data()), .empty)
        XCTAssertEqual(DataModel.check(Data("not json".utf8)), .notJSON)
        XCTAssertNil(DataModel.check(Data(#"{"entries":[]}"#.utf8)))
    }

    @MainActor
    func testExportWritesTheServerFile() async throws {
        let sender = StubSender([
            "GET /export-full": HTTPResponse(status: 200, headers: ["content-disposition": #"attachment; filename="../backup.json""#],
                                             body: Data(#"{"version":2}"#.utf8)),
        ])
        let model = DataModel(directory: tempDir())
        await model.export(.full, today: DayKey("2026-12-17")!, using: FadioContext.stub(sender).reader)
        let url = try XCTUnwrap(model.exportedFile)
        XCTAssertEqual(url.lastPathComponent, "backup.json")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), #"{"version":2}"#)
        model.cleanUpExport()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertNil(model.exportedFile)
    }

    @MainActor
    func testExportOffline() async {
        let model = DataModel(directory: tempDir())
        await model.export(.journal, today: DayKey("2026-12-17")!, using: FadioContext.stub().reader)
        XCTAssertEqual(model.exportError?.kind, .transport)
        XCTAssertNil(model.exportedFile)
    }

    @MainActor
    func testImportIsValidatedBeforeWritingAndKeepsItsKey() async {
        let sender = StubSender()
        sender.respond("POST /import/validate", json: #"{"valid":true,"entries":12}"#)
        sender.respond("POST /import-full", status: 503, json: #"{"error":"unavailable"}"#)
        let reader = FadioContext.stub(sender).reader
        let model = DataModel(directory: tempDir())
        let file = Data(#"{"entries":[]}"#.utf8)

        XCTAssertFalse(model.canConfirmImport)
        await model.validate(file, kind: .full, using: reader)
        guard case .validated(let result) = model.importState else { return XCTFail("vérification attendue") }
        XCTAssertEqual(result.imported, 12)
        XCTAssertNil(sender.requests.first?.idempotencyKey, "la vérification n'écrit rien")
        XCTAssertTrue(model.canConfirmImport)

        await model.confirmImport(using: reader)
        guard case .failed = model.importState else { return XCTFail("échec attendu") }
        let firstKey = sender.requests.last?.idempotencyKey
        XCTAssertEqual(sender.requests.last?.path, "/import-full")

        sender.respond("POST /import/validate", json: #"{"valid":true}"#)
        await model.validate(file, kind: .full, using: reader)
        sender.respond("POST /import-full", json: #"{"ok":true,"imported":12}"#)
        await model.confirmImport(using: reader)
        guard case .imported(let done) = model.importState else { return XCTFail("import attendu") }
        XCTAssertEqual(done.imported, 12)
        XCTAssertNotNil(firstKey)
        XCTAssertEqual(sender.requests.last?.idempotencyKey, firstKey, "même fichier revérifié : même clé, pas de double import")

        // Un autre fichier : une nouvelle clé.
        await model.validate(Data(#"{"entries":[1]}"#.utf8), kind: .full, using: reader)
        await model.confirmImport(using: reader)
        XCTAssertNotEqual(sender.requests.last?.idempotencyKey, firstKey)
    }

    @MainActor
    func testInvalidFileCannotBeImported() async {
        let sender = StubSender()
        sender.respond("POST /import/validate", json: #"{"valid":false,"errors":[{"message":"bad date"}]}"#)
        let model = DataModel(directory: tempDir())
        await model.validate(Data(#"{}"#.utf8), kind: .journal, using: FadioContext.stub(sender).reader)
        XCTAssertFalse(model.canConfirmImport)
        await model.confirmImport(using: FadioContext.stub(sender).reader)
        XCTAssertEqual(sender.requests.count, 1)
    }
}
