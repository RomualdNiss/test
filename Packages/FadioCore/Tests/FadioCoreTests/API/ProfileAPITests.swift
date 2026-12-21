import XCTest
@testable import FadioCore

final class ProfileAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    func testProfileFromDocumentationReadsEveryField() throws {
        let profile = try decode(UserProfile.self, #"{"id":"uuid","username":"alex","displayName":"Alex","sex":"male","birthDate":"1994-03-02","heightCm":178,"currentWeightKg":81.4,"currentWeightSource":"journal","goalType":"lose","targetWeightKg":76,"weeklyTargetKg":-0.5,"activityLevel":"light","trainingDaysPerWeek":4,"timezone":"Europe/Paris","units":"metric","language":"fr","onboardingCompleted":true}"#)
        XCTAssertEqual(profile.id, "uuid")
        XCTAssertEqual(profile.username, "alex")
        XCTAssertEqual(profile.heightCm, 178)
        XCTAssertEqual(profile.currentWeightKg, 81.4)
        XCTAssertTrue(profile.weightFollowsJournal)
        XCTAssertEqual(profile.weeklyTargetKg, -0.5)
        XCTAssertEqual(profile.activityLevelValue, .light)
        XCTAssertEqual(profile.trainingDaysPerWeek, 4)
        XCTAssertEqual(profile.unitsValue, .metric)
        XCTAssertEqual(profile.language, "fr")
        XCTAssertEqual(profile.onboardingCompleted, true)
    }

    func testProfileToleratesOtherShapes() throws {
        let profile = try decode(UserProfile.self, #"{"id":42,"heightCm":"178,5","trainingDaysPerWeek":"3","equipment":["barre","haltères"],"socialVisibility":"public","dateFormat":"iso","units":"autre"}"#)
        XCTAssertEqual(profile.id, "42")
        XCTAssertEqual(profile.heightCm, 178.5)
        XCTAssertEqual(profile.trainingDaysPerWeek, 3)
        XCTAssertEqual(profile.equipment?.values, ["barre", "haltères"])
        XCTAssertEqual(profile.socialVisibilityValue, .public)
        XCTAssertEqual(profile.dateFormatValue, .iso)
        XCTAssertEqual(profile.unitsValue, .metric)
        XCTAssertFalse(profile.weightFollowsJournal)
        XCTAssertThrowsError(try decode(UserProfile.self, #"{"username":"sans id"}"#))
    }

    func testUpdateMeBodyFromDocumentation() throws {
        let request = try Endpoints.updateMe(ProfilePatch(displayName: "Alex", heightCm: 178, activityLevel: .moderate, timezone: "Europe/Paris"))
        XCTAssertEqual(request.method, .patch)
        XCTAssertEqual(request.path, "/users/me")
        XCTAssertEqual(body(request), #"{"activityLevel":"moderate","displayName":"Alex","heightCm":178,"timezone":"Europe\/Paris"}"#)
    }

    func testProfilePatchSendsNewFields() throws {
        let patch = ProfilePatch(username: "alex", socialVisibility: .friends, targetDate: DayKey("2027-03-01"),
                                 weeklyTargetKg: -0.5, equipment: .list(["barre"]), units: .imperial, dateFormat: .dmy)
        XCTAssertEqual(body(try Endpoints.updateMe(patch)), #"{"dateFormat":"dmy","equipment":["barre"],"socialVisibility":"friends","targetDate":"2027-03-01","units":"imperial","username":"alex","weeklyTargetKg":-0.5}"#)
        XCTAssertTrue(ProfilePatch().isEmpty)
        XCTAssertFalse(patch.isEmpty)
    }

    func testCompleteOnboardingFromDocumentation() throws {
        let patch = ProfilePatch(sex: .female, birthDate: DayKey("1996-05-14"), heightCm: 165, currentWeightKg: 62, goalType: .maintain)
        let request = try Endpoints.completeOnboarding(patch)
        XCTAssertEqual(request.method, .post)
        XCTAssertEqual(request.path, "/onboarding/complete")
        XCTAssertEqual(body(request), #"{"birthDate":"1996-05-14","currentWeightKg":62,"goalType":"maintain","heightCm":165,"sex":"female"}"#)
    }

    func testTutorialAndStatusRoutes() throws {
        let tutorial = try Endpoints.setTutorialCompleted(true)
        XCTAssertEqual(tutorial.method, .post)
        XCTAssertEqual(tutorial.path, "/onboarding/tutorial")
        XCTAssertEqual(body(tutorial), #"{"completed":true}"#)
        XCTAssertNotNil(tutorial.idempotencyKey)
        XCTAssertEqual(Endpoints.onboardingStatus().path, "/onboarding/status")
        XCTAssertEqual(Endpoints.me().method, .get)
        XCTAssertEqual(Endpoints.me().path, "/users/me")
    }

    func testPrivateDataFromDocumentation() throws {
        let data = try decode(PrivateData.self, #"{"medicalNotes":"","openaiApiKey":"sk-…"}"#)
        XCTAssertEqual(data.medicalNotes, "")
        XCTAssertTrue(data.hasOpenAIKey)
        XCTAssertTrue(try decode(PrivateData.self, #"{"openaiApiKeyConfigured":true}"#).hasOpenAIKey)
        XCTAssertFalse(try decode(PrivateData.self, #"{"openaiApiKey":"  "}"#).hasOpenAIKey)
        XCTAssertFalse(try decode(PrivateData.self, "{}").hasOpenAIKey)

        XCTAssertEqual(Endpoints.privateData().path, "/users/me/private")
        let update = try Endpoints.updatePrivateData(PrivateDataPatch(openaiApiKey: "sk-…"))
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.path, "/users/me/private")
        XCTAssertEqual(body(update), #"{"openaiApiKey":"sk-…"}"#)
    }

    func testPublicProfileFlatOrWrapped() throws {
        let flat = try decode(PublicProfile.self, #"{"id":"u2","username":"sam","firstName":"Sam","lastName":"Doe","friendshipStatus":"friends"}"#)
        XCTAssertEqual(flat.id, "u2")
        XCTAssertEqual(flat.bestName, "Sam Doe")
        XCTAssertEqual(flat.friendshipStatus, "friends")

        let wrapped = try decode(PublicProfile.self, #"{"profile":{"userId":7,"displayName":"Sam","relationship":"pending","isFriend":0}}"#)
        XCTAssertEqual(wrapped.id, "7")
        XCTAssertEqual(wrapped.bestName, "Sam")
        XCTAssertEqual(wrapped.friendshipStatus, "pending")
        XCTAssertEqual(wrapped.isFriend, false)

        XCTAssertEqual(try decode(PublicProfile.self, #"{"username":"x"}"#).bestName, "x")
    }

    func testPublicProfileRouteEncodesTheIdentifier() {
        XCTAssertEqual(Endpoints.publicProfile(userId: "abc-123").path, "/users/abc-123/public-profile")
        XCTAssertEqual(Endpoints.publicProfile(userId: "a/b?c").path, "/users/a%2Fb%3Fc/public-profile")
    }
}
