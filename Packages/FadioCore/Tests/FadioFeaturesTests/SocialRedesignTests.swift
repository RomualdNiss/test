import XCTest
@testable import FadioFeatures

// Lot 5 « Social » : séance partagée riche, classement, défis sur l'appareil, confidentialité, invitation.

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

private let paris = TimeZone(identifier: "Europe/Paris")!
/// Jeudi 17 décembre 2026, 11 h à Paris.
private let thursday = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!

private func stubContext(_ sender: StubSender = StubSender()) -> FadioContext {
    FadioContext.stub(sender, now: { thursday }, timeZone: paris)
}

// MARK: Décodage (formes du serveur FitTrack)

final class SocialRedesignDecodingTests: XCTestCase {
    private let workoutPost = """
    {"id":"post:p1","type":"post","createdAt":"2026-12-17T07:10:00.000Z","actor":{"id":"u-lea","displayName":"Léa"},
     "post":{"id":"p1","userId":"u-lea","content":"","postType":"workout","commentsCount":2,
       "actor":{"id":"u-lea","displayName":"Léa"},
       "reactions":{"total":3,"byType":{"fire":3},"mine":[]},
       "payload":{"id":"s1","name":"Jambes","durationMin":58,"volumeKg":6240,"calories":430,"sets":21,"exerciseCount":7,
         "sessionNumber":120,"milestone":120,
         "exercises":[{"name":"Squat","setCount":5,"topWeightKg":95,"topReps":5},{"name":""},{"name":"Presse","setCount":4,"topWeightKg":180,"topReps":10}],
         "personalRecords":[{"exerciseName":"Squat","prType":"max_weight_kg","value":95,"unit":"kg"},{"exerciseName":"X","value":0}]}}}
    """

    func testWorkoutPostReadsPayload() throws {
        let item = try decode(FeedItem.self, workoutPost)
        XCTAssertEqual(item.postId, "p1")
        XCTAssertEqual(item.author?.id, "u-lea")
        XCTAssertEqual(item.commentCount, 2)
        XCTAssertTrue(item.allowsInteraction)
        let workout = try XCTUnwrap(item.workout)
        XCTAssertEqual(workout.sessionId, "s1")
        XCTAssertEqual(workout.durationSec, 3_480)
        XCTAssertEqual(workout.totalVolumeKg, 6_240)
        XCTAssertEqual(workout.setCount, 21)
        XCTAssertEqual(workout.activeCalories, 430)
        // L'exercice sans nom et le record nul sont ignorés, pas toute la carte.
        XCTAssertEqual(workout.exercises.map(\.name), ["Squat", "Presse"])
        XCTAssertEqual(workout.personalRecords.count, 1)
        XCTAssertEqual(workout.personalRecords.first?.kind, .maxWeight)
        XCTAssertEqual(workout.prCount, 1)
        XCTAssertEqual(workout.hiddenExerciseCount, 5)
        XCTAssertEqual(workout.sessionNumber, 120)
        XCTAssertEqual(item.post?.postType, "workout")
    }

    func testTextPostIgnoresEmptyPayloadAndAchievementIsNotInteractive() throws {
        let text = try decode(SocialPost.self, #"{"id":"p3","postType":"text","payload":{},"content":"Salut"}"#)
        XCTAssertNil(text.workout)
        let event = try decode(FeedItem.self, #"{"id":"event:9","type":"achievement","eventType":"badge_unlocked","title":"25 séances"}"#)
        XCTAssertTrue(event.isAchievement)
        XCTAssertFalse(event.allowsInteraction)
        XCTAssertEqual(event.eventType, "badge_unlocked")
        XCTAssertEqual(event.content, "25 séances")
    }

    func testOlderWorkoutShapeStillDecodes() throws {
        let post = try decode(SocialPost.self, #"{"id":"p","workout":{"sessionId":"s","durationSec":600,"totalVolumeKg":100,"prCount":2,"energy":{"activeCalories":90}}}"#)
        XCTAssertEqual(post.workout?.durationSec, 600)
        XCTAssertEqual(post.workout?.prCount, 2)
        XCTAssertEqual(post.workout?.activeCalories, 90)
        XCTAssertEqual(post.workout?.exercises, [])
    }

    func testRouteAcceptsPairsAndObjects() throws {
        let summary = try decode(SharedWorkoutSummary.self,
                                 #"{"distanceKm":5,"route":[[48.1,2.1],{"lat":48.2,"lng":2.2},{"latitude":48.3,"longitude":2.3},{"bad":1}]}"#)
        XCTAssertEqual(summary.route.count, 3)
        XCTAssertEqual(summary.route[1].latitude, 48.2)
        XCTAssertEqual(summary.distanceKm, 5)
    }

    func testLeaderboardRowReadsServerFields() throws {
        let list = try decode(LooseList<SocialLeaderboardRow>.self, """
        {"entries":[{"rank":1,"userId":"u1","displayName":"Léa","xp":1840,"level":8,"streak":5,"isSelf":false},
                    {"rank":2,"userId":"me","username":"cam","xp":1450,"level":7,"streak":12,"isSelf":true}]}
        """)
        XCTAssertEqual(list.items.count, 2)
        XCTAssertEqual(list.items[0].user?.id, "u1")
        XCTAssertEqual(list.items[1].isMe, true)
        XCTAssertEqual(list.items[1].score(for: .streak), 12)
        XCTAssertEqual(list.items[0].score(for: .level), 8)
    }
}

// MARK: Carte de séance

final class SocialWorkoutCardTests: XCTestCase {
    private func summary(_ json: String) throws -> SharedWorkoutSummary { try decode(SharedWorkoutSummary.self, json) }

    func testStrengthCardPutsRecordFirstAndKeepsThreeStats() throws {
        let workout = try summary("""
        {"durationMin":58,"volumeKg":6240,"sets":21,"calories":430,"exerciseCount":6,
         "exercises":[{"name":"Presse","setCount":4,"topWeightKg":180,"topReps":10},{"name":"Fentes","setCount":3,"topWeightKg":20,"topReps":12},
                      {"name":"Squat","setCount":5,"topWeightKg":95,"topReps":5},{"name":"Curl","setCount":3,"topWeightKg":40,"topReps":12}],
         "personalRecords":[{"exerciseName":"Presse","prType":"max_reps","value":12,"unit":"reps"},
                            {"exerciseName":"Squat","prType":"max_weight_kg","value":95,"unit":"kg"}]}
        """)
        let card = WorkoutCardHighlights.make(workout)
        XCTAssertEqual(card.headlineRecord?.exerciseName, "Squat")
        XCTAssertEqual(card.otherRecordCount, 1)
        XCTAssertEqual(card.stats, [.duration(seconds: 3_480), .volume(kg: 6_240), .sets(21)])
        // Exercices à record d'abord (Presse est le plus chargé), puis le plus chargé du reste.
        XCTAssertEqual(card.keyExercises.map(\.name), ["Presse", "Squat", "Curl"])
        XCTAssertEqual(card.moreExerciseCount, 3)
        XCTAssertEqual(card.bars.count, 4)
        XCTAssertEqual(card.bars.first?.share, 1)
        XCTAssertFalse(card.isRun)
        XCTAssertFalse(card.isEmpty)
    }

    func testZeroValuesAreAbsencesNotStats() throws {
        let card = WorkoutCardHighlights.make(try summary(#"{"durationMin":0,"volumeKg":0,"sets":0,"calories":0}"#))
        XCTAssertEqual(card.stats, [])
        XCTAssertTrue(card.isEmpty)
        XCTAssertEqual(card.bars, [])
    }

    func testRunCardComputesPaceAndRoute() throws {
        let card = WorkoutCardHighlights.make(try summary(#"{"durationSec":2628,"distanceKm":8.42,"route":[[48.0,2.0],[48.01,2.0],[48.01,2.01]]}"#))
        XCTAssertTrue(card.isRun)
        XCTAssertEqual(card.stats.count, 3)
        guard case .pace(let pace) = card.stats[1] else { return XCTFail("allure attendue") }
        XCTAssertEqual(pace, 2_628 / 8.42, accuracy: 0.001)
        XCTAssertEqual(card.route.count, 3)
        for point in card.route {
            XCTAssertTrue((0...1).contains(point.x) && (0...1).contains(point.y))
        }
        // Le nord est en haut : le point le plus au nord a le plus petit y.
        XCTAssertLessThan(card.route[1].y, card.route[0].y)
    }

    func testRouteNeedsTwoDistinctPoints() {
        XCTAssertEqual(WorkoutCardHighlights.normalizedRoute([SharedRoutePoint(latitude: 1, longitude: 1)]), [])
        XCTAssertEqual(WorkoutCardHighlights.normalizedRoute([SharedRoutePoint(latitude: 1, longitude: 1),
                                                              SharedRoutePoint(latitude: 1, longitude: 1)]), [])
    }
}

// MARK: Partage proposé, activité

final class SocialHomeLogicTests: XCTestCase {
    private func session(_ id: String, _ day: String, status: String = "completed") throws -> WorkoutSession {
        try decode(WorkoutSession.self, #"{"id":"\#(id)","entryDate":"\#(day)","status":"\#(status)"}"#)
    }

    func testSharePromptPicksLatestUnsharedRecentSession() throws {
        let today = try XCTUnwrap(DayKey("2026-12-17"))
        let feed = try decode([FeedItem].self, #"[{"id":"x","post":{"id":"p","postType":"workout","payload":{"id":"s-16"}}}]"#)
        let sessions = [try session("s-16", "2026-12-16"), try session("s-15", "2026-12-15"),
                        try session("s-10", "2026-12-10"), try session("s-17", "2026-12-17", status: "planned")]
        XCTAssertEqual(SocialSharePrompt.candidate(sessions: sessions, feed: feed, today: today)?.id, "s-15")
        XCTAssertNil(SocialSharePrompt.candidate(sessions: sessions, feed: feed, today: today, maxAgeDays: 0))
    }

    func testActiveTodayCountsFriendsWhoPostedSinceMidnightInProfileZone() throws {
        let feed = try decode([FeedItem].self, """
        [{"id":"a","author":{"id":"u1"},"createdAt":"2026-12-16T23:30:00Z"},
         {"id":"b","author":{"id":"u2"},"createdAt":"2026-12-16T22:30:00Z"},
         {"id":"c","author":{"id":"me"},"createdAt":"2026-12-17T08:00:00Z"}]
        """)
        let ctx = stubContext()
        // 23 h 30 UTC le 16 = 0 h 30 à Paris le 17 : compte ; 22 h 30 UTC = 23 h 30 la veille : non.
        XCTAssertEqual(SocialActivity.activeAuthorIDs(feed, since: ctx.today, context: ctx, excluding: "me"), ["u1"])
    }

    @MainActor
    func testHomeModelCountsUnreadAndFriendsFromDemo() async throws {
        let ctx = DemoServer.context(now: thursday, timeZone: paris)
        let model = SocialHomeModel(context: ctx, currentUserID: DemoData.userID)
        await model.load()
        XCTAssertEqual(model.friendList.map(\.name), ["Hugo", "Inès", "Léa"])
        XCTAssertEqual(model.unreadCount, 2)
        XCTAssertNil(model.friends.error)
    }

    @MainActor
    func testDemoFeedShowsRichWorkoutAndRun() async throws {
        let ctx = DemoServer.context(now: thursday, timeZone: paris)
        let feed = FeedModel(context: ctx, currentUserID: DemoData.userID)
        await feed.load()
        XCTAssertEqual(feed.items.map(\.postId), ["p1", "p2", "p3"])
        let lea = WorkoutCardHighlights.make(try XCTUnwrap(feed.items[0].workout))
        XCTAssertEqual(lea.headlineRecord?.exerciseName, "Squat")
        XCTAssertEqual(lea.keyExercises.count, 3)
        let hugo = WorkoutCardHighlights.make(try XCTUnwrap(feed.items[1].workout))
        XCTAssertTrue(hugo.isRun)
        XCTAssertFalse(hugo.route.isEmpty)
        XCTAssertNil(feed.items[2].workout)
        let detail: Fresh<SharedWorkoutDetail> = try await ctx.reader.fetch(Endpoints.postWorkout(postId: "p1"))
        XCTAssertEqual(detail.value.exercises.count, 6)
        let model = SharedWorkoutDetailModel(postID: "p1", context: ctx)
        await model.load()
        let squat = try XCTUnwrap(model.state.value?.exercises.first)
        XCTAssertEqual(squat.sets.count, 5)
        XCTAssertEqual(SharedWorkoutDetailModel.workingSets(squat).count, 4)
    }

    @MainActor
    func testAchievementReactionIsNotSent() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: #"{"items":[{"id":"event:1","type":"achievement","title":"Badge"}]}"#)
        let writer = RecordingWriter()
        let model = FeedModel(context: FadioContext.stub(sender, writer: writer, now: { thursday }), currentUserID: "me")
        await model.load()
        await model.toggleReaction(.fire, on: model.items[0])
        XCTAssertEqual(writer.writes.count, 0)
        XCTAssertEqual(model.items[0].reactions.count(for: .fire), 0)
    }
}

// MARK: Classement

final class SocialLeaderboardTests: XCTestCase {
    private func row(_ id: String, xp: Double?, streak: Int?, rank: Int? = nil, me: Bool = false) -> SocialLeaderboardRow {
        SocialLeaderboardRow(rank: rank, user: SocialUser(id: id), xp: xp, level: nil, streak: streak, isMe: me)
    }

    func testRanksByChosenMetricWithTies() {
        let rows = [row("a", xp: 100, streak: 3), row("b", xp: 300, streak: 3), row("me", xp: 200, streak: 9)]
        let byXP = SocialRanking.ranked(rows, metric: .xp, currentUserID: "me")
        XCTAssertEqual(byXP.map(\.row.user?.id), ["b", "me", "a"])
        XCTAssertEqual(byXP.map(\.rank), [1, 2, 3])
        XCTAssertTrue(byXP[1].isMe)
        let byStreak = SocialRanking.ranked(rows, metric: .streak, currentUserID: "me")
        XCTAssertEqual(byStreak.map(\.row.user?.id), ["me", "b", "a"])
        // Ex æquo : même rang, l'XP départage l'ordre.
        XCTAssertEqual(byStreak.map(\.rank), [1, 2, 2])
    }

    func testFallsBackToServerRankWithoutValues() {
        let rows = [row("a", xp: nil, streak: nil, rank: 2), row("b", xp: nil, streak: nil, rank: 1)]
        XCTAssertEqual(SocialRanking.ranked(rows, metric: .xp, currentUserID: nil).map(\.row.user?.id), ["b", "a"])
    }

    func testPodiumOrderAndGapToNext() {
        let rows = [row("a", xp: 500, streak: nil), row("b", xp: 400, streak: nil), row("me", xp: 350, streak: nil),
                    row("d", xp: 100, streak: nil)]
        let ranked = SocialRanking.ranked(rows, metric: .xp, currentUserID: "me")
        XCTAssertEqual(SocialRanking.podium(ranked).map(\.row.user?.id), ["b", "a", "me"])
        XCTAssertEqual(SocialRanking.rest(ranked).map(\.row.user?.id), ["d"])
        let gap = SocialRanking.gapToNext(ranked)
        XCTAssertEqual(gap?.ahead.row.user?.id, "b")
        XCTAssertEqual(gap?.gap, 50)
        XCTAssertNil(SocialRanking.gapToNext(SocialRanking.ranked(rows, metric: .xp, currentUserID: "a")))
        XCTAssertEqual(SocialRanking.podium(Array(ranked.prefix(2))).map(\.row.user?.id), ["a", "b"])
    }

    @MainActor
    func testModelSendsMetricAndRanksDemo() async throws {
        let sender = DemoServer.sender(now: thursday, timeZone: paris)
        let model = SocialLeaderboardModel(context: FadioContext.stub(sender, now: { thursday }, timeZone: paris),
                                           currentUserID: DemoData.userID)
        model.metric = .streak
        await model.load()
        let rows = model.rows
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows.first?.row.user?.id, DemoData.userID)
        XCTAssertTrue(rows.first?.isMe ?? false)
        XCTAssertEqual(Endpoints.leaderboard(metric: SocialLeaderboardMetric.streak.rawValue).query["metric"], "streak")
    }
}

// MARK: Défis

final class SocialChallengeTests: XCTestCase {
    private func session(_ id: String, _ day: String, minutes: Double, calories: Double, status: String = "completed") throws -> WorkoutSession {
        try decode(WorkoutSession.self, """
        {"id":"\(id)","entryDate":"\(day)","status":"\(status)","durationSec":\(minutes * 60),"energy":{"activeCalories":\(calories)}}
        """)
    }

    func testRangesFollowWeekAndMonth() throws {
        let ctx = stubContext()
        let week = ChallengeRules.range(.week, containing: ctx.today, context: ctx)
        XCTAssertEqual(week.start.rawValue, "2026-12-14")
        XCTAssertEqual(week.end.rawValue, "2026-12-20")
        let month = ChallengeRules.range(.month, containing: ctx.today, context: ctx)
        XCTAssertEqual(month.start.rawValue, "2026-12-01")
        XCTAssertEqual(month.end.rawValue, "2026-12-31")
        let feb = ChallengeRules.range(.month, containing: try XCTUnwrap(DayKey("2028-02-10")), context: ctx)
        XCTAssertEqual(feb.end.rawValue, "2028-02-29")
    }

    func testValuesComeFromCompletedSessionsInRange() throws {
        let sessions = [try session("a", "2026-12-14", minutes: 60, calories: 400),
                        try session("b", "2026-12-14", minutes: 30, calories: 200),
                        try session("c", "2026-12-16", minutes: 45, calories: 300),
                        try session("d", "2026-12-13", minutes: 50, calories: 350),
                        try session("e", "2026-12-17", minutes: 50, calories: 350, status: "planned")]
        let from = try XCTUnwrap(DayKey("2026-12-14")), to = try XCTUnwrap(DayKey("2026-12-20"))
        XCTAssertEqual(ChallengeRules.value(.workouts, sessions: sessions, from: from, to: to), 3)
        XCTAssertEqual(ChallengeRules.value(.activeDays, sessions: sessions, from: from, to: to), 2)
        XCTAssertEqual(ChallengeRules.value(.minutes, sessions: sessions, from: from, to: to), 135)
        XCTAssertEqual(ChallengeRules.value(.calories, sessions: sessions, from: from, to: to), 900)
    }

    func testSummaryStatusDaysLeftAndStandings() throws {
        let ctx = stubContext()
        let range = ChallengeRules.range(.week, containing: ctx.today, context: ctx)
        let challenge = SocialChallenge(id: "c", metric: .workouts, period: .week, target: 3, start: range.start, end: range.end,
                                        share: ChallengeShare(isOwner: true, participants: [
                                            ChallengeParticipant(id: "moi", name: "Camille", isMe: true, value: 2),
                                            ChallengeParticipant(id: "u1", name: "Léa", value: 2),
                                            ChallengeParticipant(id: "u2", name: "Hugo", value: 5),
                                            ChallengeParticipant(id: "u3", name: "Nora", hasJoined: false, value: nil)]))
        // Partagé : seules les valeurs du serveur comptent, jamais mes séances lues ici.
        let sessions = [try session("a", "2026-12-14", minutes: 60, calories: 400)]
        let summary = ChallengeSummary.make(challenge, sessions: sessions, today: ctx.today, context: ctx)
        XCTAssertEqual(summary.myValue, 2)
        XCTAssertEqual(summary.progress, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(summary.status, .active)
        XCTAssertEqual(summary.daysLeft, 4) // jeudi → dimanche
        XCTAssertEqual(summary.standings.map(\.id), ["u2", "moi", "u1"])
        XCTAssertEqual(summary.standings.map(\.rank), [1, 2, 2])
        XCTAssertNil(summary.standings[1].name, "moi")
        XCTAssertEqual(summary.waitingCount, 1, "Nora n'a pas répondu : pas de valeur, pas de rang")

        // Pas encore envoyé : ma progression vient de mes séances.
        var local = challenge
        local.share = nil
        let three = try ["2026-12-14", "2026-12-16", "2026-12-17"].map { try session($0, $0, minutes: 10, calories: 50) }
        let done = ChallengeSummary.make(local, sessions: three, today: ctx.today, context: ctx)
        XCTAssertEqual(done.status, .completed)
        XCTAssertEqual(done.progress, 1)
        let later = ChallengeSummary.make(challenge, sessions: sessions, today: range.end.adding(days: 3), context: ctx)
        XCTAssertEqual(later.status, .ended)
        XCTAssertEqual(later.daysLeft, 0)
    }

    @MainActor
    private func makeModel(_ json: String?, writer: RecordingWriter = RecordingWriter(),
                       store: SocialChallengeStoring = InMemorySocialChallengeStore()) -> (SocialChallengesModel, StubSender) {
        let sender = StubSender()
        sender.respond("GET /workouts/sessions", json: #"{"sessions":[]}"#)
        if let json { sender.respond("GET /social/challenges", json: json) }
        let now = thursday
        let context = FadioContext.stub(sender, writer: writer, now: { now }, timeZone: paris)
        return (SocialChallengesModel(context: context, book: SocialChallengeBook(store: store)), sender)
    }

    private func list(id: String, isOwner: Bool = true, myStatus: String = "joined", start: String = "2026-12-14", end: String = "2026-12-20") -> String {
        """
        {"configured":true,"challenges":[{"id":"\(id)","metric":"workouts","period":"week","target":3,"start":"\(start)","end":"\(end)",
        "ownerId":"\(isOwner ? "moi" : "u-lea")","isOwner":\(isOwner),"myStatus":"\(myStatus)","participants":[
        {"user":{"id":"moi","displayName":"Camille"},"isMe":true,"status":"\(myStatus)","value":\(myStatus == "joined" ? "2" : "null")},
        {"user":{"id":"u-lea","displayName":"Léa"},"isMe":false,"status":"joined","value":null}]}]}
        """
    }

    @MainActor
    func testChallengeWaitsForAServerThatKnowsItThenLeavesOnce() async throws {
        let store = InMemorySocialChallengeStore()
        let writer = RecordingWriter()
        let (model, sender) = makeModel(nil, writer: writer, store: store)
        let created = model.create(metric: .workouts, period: .week, target: 50, friendIDs: ["u-lea"])
        XCTAssertEqual(created.target, 7)
        XCTAssertEqual(created.start.rawValue, "2026-12-14")
        XCTAssertEqual(created.id, created.id.lowercased())

        // Hors ligne, route inconnue, puis table absente : rien ne part, le défi reste.
        await model.load()
        sender.respond("GET /social/challenges", status: 404, json: #"{"error":"not-found"}"#)
        await model.load()
        sender.respond("GET /social/challenges", json: #"{"configured":false,"challenges":[]}"#)
        await model.load()
        XCTAssertTrue(writer.writes.isEmpty)
        XCTAssertFalse(model.isShared)
        XCTAssertEqual(model.challenges.map(\.id), [created.id])

        // Le serveur est prêt : un seul envoi, même avec deux écrans.
        sender.respond("GET /social/challenges", json: #"{"configured":true,"challenges":[]}"#)
        await model.load()
        await model.load()
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/challenges"])
        let body = String(decoding: try XCTUnwrap(writer.writes.first?.request.body), as: UTF8.self)
        XCTAssertTrue(body.contains("u-lea"))
        XCTAssertEqual(model.challenges.count, 1, "visible en attendant la réponse")

        sender.respond("GET /social/challenges", json: list(id: created.id))
        await model.load()
        XCTAssertEqual(SocialChallengeBook(store: store).challenges, [])
        XCTAssertEqual(model.challenges.count, 1)
        XCTAssertNotNil(model.challenges.first?.share)
        XCTAssertEqual(model.summaries.first?.myValue, 2)
    }

    @MainActor
    func testInvitationIsAnsweredAtOnceAndNotUndoneByAnOldAnswer() async throws {
        let writer = RecordingWriter()
        writer.keepsPending = true
        let (model, sender) = makeModel(list(id: "d1", isOwner: false, myStatus: "invited"), writer: writer)
        await model.load()
        let invitation = try XCTUnwrap(model.summaries.first)
        XCTAssertTrue(invitation.isInvitation)
        XCTAssertEqual(invitation.challenge.share?.ownerName, "Léa")
        XCTAssertEqual(invitation.standings, [], "aucune valeur avant d'avoir rejoint")
        XCTAssertEqual(invitation.joinedCount, 1)

        await model.answer(invitation.challenge, accept: true)
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/challenges/d1/accept"])
        XCTAssertEqual(model.summaries.first?.isInvitation, false)
        await model.load()
        XCTAssertEqual(model.summaries.first?.isInvitation, false, "l'envoi attend encore : l'ancienne réponse ne l'annule pas")

        writer.keepsPending = false
        sender.respond("GET /social/challenges", json: list(id: "d1", isOwner: false))
        await model.load()
        XCTAssertEqual(model.summaries.first?.myValue, 2)
        // Quitter le défi d'un ami, sans le supprimer.
        await model.remove(try XCTUnwrap(model.challenges.first))
        XCTAssertEqual(writer.writes.last?.request.path, "/social/challenges/d1/decline")
        XCTAssertEqual(model.challenges, [])
    }

    @MainActor
    func testOwnerDeletesAndPastInvitationsDisappear() async throws {
        let writer = RecordingWriter()
        let (mine, _) = makeModel(list(id: "d1"), writer: writer)
        await mine.load()
        await mine.remove(try XCTUnwrap(mine.challenges.first))
        XCTAssertEqual(writer.writes.map(\.request.method), [.delete])
        let (late, _) = makeModel(list(id: "d2", isOwner: false, myStatus: "invited", start: "2026-12-07", end: "2026-12-13"))
        await late.load()
        XCTAssertEqual(late.challenges, [])
    }

    /// La liste gardée par l'ancienne version (avec `isDemo` et `demoParticipants`) reste lisible.
    @MainActor
    func testOldBookIsStillRead() async throws {
        let store = InMemorySocialChallengeStore()
        store.saveData(Data(#"[{"id":"A","metric":"workouts","period":"week","target":3,"start":"2026-12-14","end":"2026-12-20","invitedFriendIDs":["u"],"isDemo":false,"demoParticipants":[]}]"#.utf8))
        XCTAssertEqual(SocialChallengeBook(store: store).challenges.map(\.id), ["A"])
    }

    @MainActor
    func testDemoShowsAChallengeAndAnInvitation() async throws {
        let ctx = DemoServer.context(now: thursday, timeZone: paris)
        let model = SocialChallengesModel(context: ctx, book: SocialChallengeBook(store: InMemorySocialChallengeStore()))
        await model.load()
        XCTAssertEqual(model.summaries.map(\.isInvitation), [true, false])
        XCTAssertEqual(model.summaries.last?.standings.count, 3)
        XCTAssertEqual(model.summaries.last?.waitingCount, 1)
    }

    func testChallengeNotificationsOpenTheChallenges() {
        for type in ["challenge_invite_received", "challenge_accepted"] {
            XCTAssertEqual(NotificationLink.link(userInfo: ["type": type]), .screen(.challenges))
            XCTAssertEqual(NotificationGroup.kind(of: type), .challenge)
        }
        XCTAssertEqual(NotificationGroup(id: "n", kind: .challenge).target, .challenges)
        XCTAssertTrue(NotificationGroup(id: "n", kind: .challenge, rawType: "challenge_accepted").isChallengeAccepted)
        XCTAssertFalse(NotificationGroup(id: "n", kind: .challenge, rawType: "challenge_invite_received").isChallengeAccepted)
    }
}

// MARK: Confidentialité et invitation

final class SocialPrivacyInviteTests: XCTestCase {
    func testPrivacyFollowsProfileVisibilityAndNeverSharesBody() {
        let privateLines = SocialPrivacy.lines(profileVisibility: .private)
        XCTAssertEqual(privateLines.first { $0.kind == .profile }?.audience, .onlyMe)
        XCTAssertEqual(SocialPrivacy.lines(profileVisibility: .public).first { $0.kind == .profile }?.audience, .everyone)
        XCTAssertEqual(SocialPrivacy.lines(profileVisibility: nil).first { $0.kind == .profile }?.audience, .friends)
        XCTAssertEqual(privateLines.first { $0.kind == .weight }?.audience, .never)
        XCTAssertEqual(privateLines.first { $0.kind == .nutrition }?.audience, .never)
        XCTAssertEqual(privateLines.first { $0.kind == .runs }?.audience, .notAvailable)
        XCTAssertEqual(Set(privateLines.map(\.kind)), Set(SocialDataKind.allCases))
    }

    func testInviteLinkMatchesTheWebAndRoundTrips() throws {
        let url = try XCTUnwrap(SocialInvite.link(username: " @Camille "))
        XCTAssertEqual(url.absoluteString, "https://fit-track-eight-iota.vercel.app/#/social/camille")
        XCTAssertEqual(SocialInvite.username(from: url), "camille")
        XCTAssertEqual(SocialInvite.username(from: try XCTUnwrap(URL(string: "fadiotest://social/Lea"))), "lea")
        XCTAssertNil(SocialInvite.link(username: "  "))
        XCTAssertNil(SocialInvite.link(username: nil))
        XCTAssertNil(SocialInvite.username(from: try XCTUnwrap(URL(string: "https://example.com/#/nutrition"))))
    }
}

final class ChallengeStandingPhotoTests: XCTestCase {
    private func standing(id: String, username: String?, isMe: Bool = false) -> ChallengeSummary.Standing {
        ChallengeSummary.Standing(id: id, name: "Léa", username: username, value: 1, isMe: isMe, rank: 1)
    }

    func testFriendFoundByIdThenByUsername() {
        let lea = PersonRow(id: "u-lea", name: "Léa", username: "lea", avatarURL: URL(string: "https://example.com/lea.jpg"))
        let friends = [PersonRow(id: "u-hugo", name: "Hugo", username: "hugo"), lea]
        XCTAssertEqual(standing(id: "u-lea", username: nil).friend(among: friends), lea)
        XCTAssertEqual(standing(id: "autre-id", username: "@Lea ").friend(among: friends), lea, "pseudo sans @, casse ignorée")
        XCTAssertNil(standing(id: "autre-id", username: nil).friend(among: friends))
        XCTAssertNil(standing(id: "autre-id", username: "nora").friend(among: friends))
        XCTAssertNil(standing(id: "u-lea", username: "lea", isMe: true).friend(among: friends), "moi : ma propre photo, pas un ami")
    }

    /// Le défi d'exemple montre les photos de Léa et Hugo : ses participants sont les amis de la démo.
    @MainActor
    func testDemoChallengeParticipantsAreDemoFriends() async throws {
        let now = try XCTUnwrap(SocialTime.date("2026-12-21T09:00:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let context = DemoServer.context(now: now, timeZone: zone)
        let home = SocialHomeModel(context: context, currentUserID: nil)
        await home.load()
        XCTAssertFalse(home.friendList.isEmpty)
        let model = SocialChallengesModel(context: context, book: SocialChallengeBook(store: InMemorySocialChallengeStore()))
        await model.load()
        let summary = try XCTUnwrap(model.summaries.last)
        let others = summary.standings.filter { !$0.isMe }
        XCTAssertEqual(others.count, 2)
        for standing in others {
            XCTAssertNotNil(standing.friend(among: home.friendList), standing.id)
        }
        let withPhoto = others.filter { $0.friend(among: home.friendList)?.avatarURL != nil }.compactMap(\.name)
        XCTAssertEqual(Set(withPhoto), ["Léa", "Hugo"])
    }
}
