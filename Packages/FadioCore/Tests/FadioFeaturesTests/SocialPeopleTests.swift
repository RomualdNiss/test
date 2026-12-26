import XCTest
@testable import FadioFeatures

private let fixedNow = SocialTime.date("2026-12-26T12:00:00Z")!
private let paris = TimeZone(identifier: "Europe/Paris")!

private func context(_ sender: StubSender = StubSender(), writer: RecordingWriter = RecordingWriter()) -> FadioContext {
    FadioContext.stub(sender, writer: writer, now: { fixedNow }, timeZone: paris)
}

/// La barre : ce qui est affiché en premier est ce que la flèche ouvre.
final class BarSearchOrderTests: XCTestCase {
    func testCloseResultsFirstFoodsLast() {
        XCTAssertEqual(BarSearchOrder.groups(found: [.exercises, .sessions], close: [.exercises, .sessions], named: false),
                       [.exercises, .sessions, .foods])
    }

    func testFoodsFirstWhenNothingIsClose() {
        XCTAssertEqual(BarSearchOrder.groups(found: [.exercises], close: [], named: false), [.foods, .exercises])
        XCTAssertEqual(BarSearchOrder.groups(found: [], close: [], named: false), [.foods])
    }

    func testNamedScreenLeadsAndNothingIsRepeated() {
        XCTAssertEqual(BarSearchOrder.groups(found: [.exercises, .screens], close: [.exercises, .screens], named: true),
                       [.screens, .exercises, .foods])
    }

    func testLooseGroupsFollowFoods() {
        XCTAssertEqual(BarSearchOrder.groups(found: [.exercises, .routines], close: [.routines], named: false),
                       [.routines, .exercises, .foods])
    }

    @MainActor
    func testLettersInsideAWordAreNotClose() async {
        let sender = StubSender()
        sender.respond("GET /workouts/exercises", json: #"{"exercises":[{"id":"e1","name":"Développé couché"},{"id":"e2","name":"Tirage horizontal"}]}"#)
        sender.respond("GET /workouts/routines", json: #"{"routines":[]}"#)
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[]}"#)
        let search = GlobalSearchModel(context: context(sender))
        await search.load()
        let bench = SearchHit.exercise(id: "e1", name: "Développé couché", detail: nil)
        let row = SearchHit.exercise(id: "e2", name: "Tirage horizontal", detail: nil)
        XCTAssertTrue(search.isClose(bench, to: "dév"))
        XCTAssertFalse(search.isClose(row, to: "riz"), "« riz » dans « horizontal » ne passe pas devant les aliments")
        XCTAssertFalse(search.isClose(bench, to: "poulet"))
    }

    @MainActor
    func testNothingToSendOnAQuestion() async {
        let bar = FadioBarModel(today: TodayModel(context: context(), memory: TodayMemory(store: InMemoryTodayStore())), router: AppRouter())
        bar.text = "combien de calories il me reste ?"
        XCTAssertFalse(bar.canSubmit)
        bar.text = "500 ml d'eau"
        XCTAssertTrue(bar.canSubmit)
        bar.text = ""
        XCTAssertFalse(bar.canSubmit)
    }
}

final class SocialProfileTests: XCTestCase {
    private let friendJSON = """
    {"profile":{"id":"u1","username":"chloe","displayName":"Chloé","bio":"Muscu"},
     "relationship":{"isSelf":false,"isFriend":true,"status":"accepted","direction":"outgoing","requestId":7},
     "access":{"visibility":"friends","canViewDetails":true,"reason":"friend"},
     "stats":{"posts":3,"comments":1,"badges":9,"workouts":48},
     "streaks":[{"streakType":"steps_goal","currentCount":2},{"streakType":"logging","currentCount":6,"bestCount":9}],
     "badges":[{"id":"b","earnedAt":"2026-12-01T10:00:00Z","context":{},"badge":{"key":"workouts_25","name":"25 séances"}}]}
    """

    private func summary(_ json: String) throws -> FriendActivitySummary {
        try JSONCoding.decoder.decode(FriendActivitySummary.self, from: Data(json.utf8))
    }

    func testReadsTheNumbersWhereTheServerPutsThem() throws {
        let value = try summary(friendJSON)
        XCTAssertEqual(value.workoutsCount, 48)
        XCTAssertEqual(value.currentStreak, 6)
        XCTAssertEqual(value.badgeCount, 9)
        XCTAssertEqual(value.badges.map(\.name), ["25 séances"])
        XCTAssertEqual(value.relationship?.requestId, "7")
        XCTAssertEqual(SocialProfileSnapshot(value).hiddenBadges(shown: 4), 8)
    }

    func testClosedProfileShowsNoNumbers() throws {
        let value = try summary("""
        {"profile":{"id":"u1","username":"max"},"relationship":{"isSelf":false,"isFriend":false,"status":"none"},
         "access":{"visibility":"private","canViewDetails":false},"stats":null,"streaks":[],"badges":[]}
        """)
        XCTAssertFalse(value.canViewDetails)
        XCTAssertNil(value.workoutsCount)
        XCTAssertNil(value.currentStreak)
        XCTAssertEqual(SocialProfileSnapshot(value).visibility, .private)
    }

    func testPreviewFollowsTheServerRule() throws {
        let mine = SocialProfileSnapshot(try summary(friendJSON))
        XCTAssertTrue(mine.seen(by: .friend, visibility: .friends).showsDetails)
        let stranger = mine.seen(by: .everyone, visibility: .friends)
        XCTAssertFalse(stranger.showsDetails)
        XCTAssertNil(stranger.workouts)
        XCTAssertNil(stranger.bio)
        XCTAssertTrue(stranger.badges.isEmpty)
        XCTAssertTrue(mine.seen(by: .everyone, visibility: .public).showsDetails)
        XCTAssertFalse(mine.seen(by: .friend, visibility: .private).showsDetails)
    }

    /// La démo répond avec les mêmes formes que le vrai serveur : profil d'ami, de moi, d'un inconnu.
    @MainActor
    func testDemoProfiles() async throws {
        let ctx = DemoServer.context(now: fixedNow, timeZone: paris)
        let lea = FriendProfileModel(userID: "u-lea", context: ctx, currentUserID: DemoData.userID)
        await lea.load()
        XCTAssertEqual(lea.relation, .friend)
        XCTAssertEqual(lea.snapshot?.workouts, 48)
        XCTAssertEqual(lea.posts.value?.map(\.id), ["p1"])
        let nora = FriendProfileModel(userID: "u-nora", context: ctx, currentUserID: DemoData.userID)
        await nora.load()
        XCTAssertEqual(nora.relation, .stranger)
        XCTAssertEqual(nora.snapshot?.showsDetails, false)
        let me = ProfileVisibilityModel(userID: DemoData.userID, visibility: .friends, context: ctx)
        await me.load()
        XCTAssertEqual(me.preview(as: .friend)?.showsDetails, true)
        XCTAssertEqual(me.preview(as: .everyone)?.showsDetails, false)
        let search = FriendsModel(context: ctx, currentUserID: DemoData.userID)
        await search.search("lea")
        XCTAssertEqual(search.searchResults.value?.map(\.id), ["u-lea", "u-lea-m"])
    }

    @MainActor
    func testInviteFromAProfile() async throws {
        let sender = StubSender()
        sender.respond("GET /social/users/u1/activity-summary", json: """
        {"profile":{"id":"u1","username":"max"},"relationship":{"isSelf":false,"isFriend":false,"status":"none"},"access":{"canViewDetails":false}}
        """)
        sender.respond("GET /social/posts", json: #"{"posts":[]}"#)
        let writer = RecordingWriter()
        let model = FriendProfileModel(userID: "u1", context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        XCTAssertEqual(model.relation, .stranger)
        await model.invite()
        XCTAssertEqual(model.relation, .requestSent)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/friends/requests")
        await model.load()
        XCTAssertEqual(model.relation, .requestSent, "tant que le serveur ne le sait pas, mon geste reste affiché")
    }

    @MainActor
    func testAcceptFromAProfile() async throws {
        let sender = StubSender()
        sender.respond("GET /social/users/u1/activity-summary", json: """
        {"profile":{"id":"u1","username":"max"},"relationship":{"isSelf":false,"isFriend":false,"status":"pending","direction":"incoming","requestId":"r9"}}
        """)
        let writer = RecordingWriter()
        let model = FriendProfileModel(userID: "u1", context: context(sender, writer: writer))
        await model.load()
        XCTAssertEqual(model.relation, .requestReceived(id: "r9"))
        await model.accept()
        XCTAssertEqual(model.relation, .friend)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/friends/requests/r9/accept")
    }

    @MainActor
    func testRefusedVisibilityComesBack() async {
        let model = ProfileVisibilityModel(userID: "me", visibility: .friends, context: context())
        let saved = await model.choose(.public)
        XCTAssertFalse(saved)
        XCTAssertEqual(model.visibility, .friends)
        XCTAssertNotNil(model.writeError)
    }

    @MainActor
    func testVisibilityIsSaved() async {
        let sender = StubSender()
        sender.respond("PATCH /users/me", json: "{}")
        let model = ProfileVisibilityModel(userID: "me", visibility: nil, context: context(sender))
        let saved = await model.choose(.private)
        XCTAssertTrue(saved)
        XCTAssertEqual(model.visibility, .private)
    }
}

final class SocialPeopleTests: XCTestCase {
    @MainActor
    func testRemindOnlyWhenTheServerAllowsIt() async {
        let sender = StubSender()
        sender.respond("GET /social/friends", json: "[]")
        sender.respond("GET /social/friends/requests", json: """
        {"received":[],"sent":[{"id":"r1","to":{"id":"u1","username":"max"},"canRemind":true},{"id":"r2","to":{"id":"u2","username":"zoe"}}]}
        """)
        let writer = RecordingWriter()
        let model = FriendsModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        XCTAssertEqual(model.value.sent.map(\.canRemind), [true, false])
        await model.remind(model.value.sent[1])
        XCTAssertTrue(writer.writes.isEmpty)
        await model.remind(model.value.sent[0])
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/friends/requests/r1/remind"])
        XCTAssertFalse(model.value.sent[0].canRemind)
    }

    func testAnInviteKnownByTheServerIsNotListedTwice() {
        var state = FriendsState(sent: [RequestRow(id: "r1", person: PersonRow(id: "u1", username: "max"))])
        state.keepPending(["Max", "zoe"])
        XCTAssertEqual(state.pendingInvites, ["zoe"])
    }

    @MainActor
    func testSearchDropsTheAtSign() async {
        let sender = StubSender()
        sender.respond("GET /social/users/search", json: #"{"users":[{"id":"u1","username":"lea"}]}"#)
        let model = FriendsModel(context: context(sender), currentUserID: "me")
        await model.search(" @lea ")
        XCTAssertEqual(sender.requests.last?.query["q"], "lea")
        XCTAssertEqual(model.searchResults.value?.map(\.id), ["u1"])
    }

    func testProfileLinkOpensTheSearch() throws {
        let link = try XCTUnwrap(DeepLink(url: try XCTUnwrap(URL(string: "fadiotest://social/Lea"))))
        XCTAssertEqual(link, .person(username: "lea"))
        XCTAssertEqual(DeepLink(url: link.url), link)
        XCTAssertEqual(link.command(today: context().today, fromURL: true), .present(.social(.findFriend(username: "lea")), on: .social))
        XCTAssertEqual(DeepLink(url: try XCTUnwrap(URL(string: "fadiotest://social"))), .social)
    }

    func testRepliesAreGroupedUnderTheirComment() {
        let items = [CommentItem(id: "a", content: "1"), CommentItem(id: "b", parentID: "a", content: "2", depth: 1),
                     CommentItem(id: "c", content: "3")]
        let groups = CommentThread.groups(items)
        XCTAssertEqual(groups.map(\.id), ["a", "c"])
        XCTAssertEqual(groups[0].replies.map(\.id), ["b"])
        XCTAssertTrue(groups[1].replies.isEmpty)
    }

    func testRingOpensTheLatestPostOfTheDay() throws {
        let feed = try JSONCoding.decoder.decode([FeedItem].self, from: Data("""
        [{"id":"a","author":{"id":"u1"},"createdAt":"2026-12-26T08:00:00Z"},{"id":"b","author":{"id":"u1"},"createdAt":"2026-12-26T10:00:00Z"},
         {"id":"c","author":{"id":"u2"},"createdAt":"2026-12-25T10:00:00Z"}]
        """.utf8))
        let ctx = context()
        XCTAssertEqual(SocialActivity.latestItem(by: "u1", in: feed, since: ctx.today, context: ctx)?.id, "b")
        XCTAssertNil(SocialActivity.latestItem(by: "u2", in: feed, since: ctx.today, context: ctx))
    }
}

final class NewPostTests: XCTestCase {
    @MainActor
    func testTextPost() async throws {
        let writer = RecordingWriter()
        let model = NewPostModel(context: context(writer: writer))
        XCTAssertFalse(model.canPublish)
        model.text = "  Qui vient demain ?  "
        model.visibility = .public
        await model.publish()
        XCTAssertTrue(model.isPublished)
        let write = try XCTUnwrap(writer.writes.first)
        XCTAssertEqual(write.request.path, "/social/posts")
        let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(write.request.body)) as? [String: Any]
        XCTAssertEqual(body?["content"] as? String, "Qui vient demain ?")
        XCTAssertEqual(body?["visibility"] as? String, "public")
    }

    @MainActor
    func testPostWithAWorkoutNeedsNoText() async throws {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[{"id":"s1","name":"Dos","status":"completed","entryDate":"2026-12-24"}]}"#)
        let writer = RecordingWriter()
        let model = NewPostModel(context: context(sender, writer: writer))
        await model.load()
        model.session = try XCTUnwrap(model.recentSessions.value?.first)
        XCTAssertTrue(model.canPublish)
        XCTAssertEqual(model.limit, ShareWorkoutModel.noteLimit)
        await model.publish()
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/workouts/s1/share"])
    }
}
