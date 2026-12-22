import XCTest
@testable import FadioFeatures

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
}

/// 17 décembre 2026, 10 h à Paris.
private let fixedNow = Date(timeIntervalSince1970: 1_797_498_000)

private func context(_ sender: StubSender = StubSender(), writer: RecordingWriter = RecordingWriter()) -> FadioContext {
    FadioContext.stub(sender, writer: writer, now: { fixedNow })
}

final class YouNotificationTests: XCTestCase {
    private let json = """
    [
      {"id":"n1","type":"post_reaction","postId":"p1","actor":{"id":"u1","displayName":"Léa"},"createdAt":"2026-12-17T08:00:00Z"},
      {"id":"n2","type":"post_reaction","postId":"p1","actor":{"id":"u2","displayName":"Tom"},"createdAt":"2026-12-17T07:00:00Z","readAt":"2026-12-17T07:30:00Z"},
      {"id":"n3","type":"post_reaction","postId":"p1","actor":{"id":"u1","displayName":"Léa"},"createdAt":"2026-12-17T06:00:00Z"},
      {"id":"n4","type":"comment","postId":"p1","actor":{"id":"u3"},"createdAt":"2026-12-17T05:00:00Z"},
      {"id":"n5","type":"friend_request","actor":{"id":"u4","username":"max"},"createdAt":"2026-12-16T20:00:00Z","read":true},
      {"id":"n6","type":"friend_accepted","actor":{"id":"u5"},"createdAt":"2026-12-16T23:30:00Z"},
      {"id":"n7","type":"badge_unlocked","createdAt":"2026-12-10T12:00:00Z"}
    ]
    """

    func testGroupsReactionsOnSamePostPerDay() throws {
        let list = try decode([SocialNotification].self, json)
        let sections = NotificationGrouping.sections(list, context: context())
        // 16 déc. 23 h 30 UTC = 17 déc. 0 h 30 à Paris : même jour que les réactions.
        XCTAssertEqual(sections.map { $0.day?.rawValue }, ["2026-12-17", "2026-12-16", "2026-12-10"])
        let today = sections[0].groups
        XCTAssertEqual(today.map(\.kind), [.reaction, .comment, .friendAccepted])
        XCTAssertEqual(today[0].notificationIDs, ["n1", "n2", "n3"])
        XCTAssertEqual(today[0].actors.map(\.id), ["u1", "u2"], "une personne n'apparaît qu'une fois")
        XCTAssertEqual(today[0].otherActorCount, 1)
        XCTAssertFalse(today[0].isRead, "un groupe est lu seulement si tout est lu")
        XCTAssertEqual(today[0].target, .comments(postId: "p1"))
        XCTAssertEqual(today[2].target, .profile(userId: "u5"))
        XCTAssertEqual(sections[1].groups.first?.target, .friends)
        XCTAssertEqual(sections[1].groups.first?.isRead, true)
        XCTAssertEqual(sections[2].groups.first?.target, .badges)
    }

    @MainActor
    func testMarkReadAndMarkAllReadAreOptimistic() async throws {
        let sender = StubSender()
        sender.respond("GET /social/notifications", json: "{\"notifications\":\(json)}")
        let writer = RecordingWriter()
        let model = NotificationsModel(context: context(sender, writer: writer))
        await model.load()
        XCTAssertEqual(model.unreadCount, 5)

        let group = try XCTUnwrap(model.sections.first?.groups.first { $0.kind == .reaction })
        await model.markRead(group)
        XCTAssertEqual(model.unreadCount, 3, "n1 et n3 lues ; n2 l'était déjà")
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/notifications/n1/read", "/social/notifications/n3/read"],
                       "rien n'est envoyé pour une notification déjà lue")

        await model.markAllRead()
        XCTAssertEqual(model.unreadCount, 0)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/notifications/read-all")
        await model.markAllRead()
        XCTAssertEqual(writer.writes.count, 3, "rien à envoyer quand tout est lu")
    }

    @MainActor
    func testNotificationPaginationUsesBeforeAndDropsDuplicates() async throws {
        let sender = StubSender()
        sender.respond("GET /social/notifications", json: """
        [{"id":"a","createdAt":"2026-12-17T09:00:00Z"},{"id":"b","createdAt":"2026-12-17T08:00:00Z"}]
        """)
        let model = NotificationsModel(context: context(sender), pageSize: 2)
        await model.load()
        XCTAssertTrue(model.canLoadMore)
        await model.loadMore()
        XCTAssertEqual(sender.requests.last?.query["before"], "2026-12-17T08:00:00Z")
        // Le stub rend la même page : aucun doublon, et une page pleine garde la suite ouverte.
        XCTAssertEqual(model.state.value?.map(\.id), ["a", "b"])
    }
}

final class YouFeedTests: XCTestCase {
    private let feed = """
    {"items":[
      {"id":"f1","type":"post","post":{"id":"p1","author":{"id":"me"},"content":"Séance du jour","reactions":{"counts":{"fire":2},"mine":["fire"]},"commentCount":1},"createdAt":"2026-12-17T08:00:00Z"},
      {"id":"p2","author":{"id":"u2","displayName":"Léa"},"content":"Bravo","reactions":[{"type":"like","count":1}],"createdAt":"2026-12-16T08:00:00Z"}
    ]}
    """

    @MainActor
    func testReactionsAreOptimisticAndQueued() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: feed)
        let writer = RecordingWriter()
        let model = FeedModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        XCTAssertEqual(model.items.count, 2)

        await model.toggleReaction(.fire, on: model.items[0])
        XCTAssertEqual(model.items[0].reactions.count(for: .fire), 1)
        XCTAssertFalse(model.items[0].reactions.isMine(.fire))
        XCTAssertEqual(writer.writes.last?.request.method, .delete)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/posts/p1/reactions/fire")

        await model.toggleReaction(.like, on: model.items[1])
        XCTAssertEqual(model.items[1].reactions.count(for: .like), 2)
        XCTAssertTrue(model.items[1].reactions.isMine(.like))
        XCTAssertEqual(writer.writes.last?.request.method, .post)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/posts/p2/reactions")
    }

    @MainActor
    func testReactingReplacesMyReaction() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: feed)
        let writer = RecordingWriter()
        let model = FeedModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()

        // Même en repartant d'une ancienne copie, une seule réaction reste.
        let stale = model.items[0]
        await model.react(.strong, on: stale)
        XCTAssertEqual(model.items[0].reactions.mine, ["strong"])
        XCTAssertEqual(writer.writes.map(\.request.method), [.delete, .post])
        await model.react(nil, on: stale)
        XCTAssertNil(model.items[0].reactions.myReaction)
        XCTAssertEqual(writer.writes.last?.request.path, "/social/posts/p1/reactions/strong")

        // Le retrait échoue : l'ancienne reste, la nouvelle n'est pas ajoutée.
        await model.react(.fire, on: stale)
        writer.failure = APIError(kind: .notSignedIn)
        await model.react(.like, on: stale)
        XCTAssertEqual(model.items[0].reactions.mine, ["fire"])
    }

    @MainActor
    func testFailedEnqueueRollsBackReaction() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: feed)
        let writer = RecordingWriter()
        writer.failure = APIError(kind: .notSignedIn)
        let model = FeedModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        await model.toggleReaction(.strong, on: model.items[1])
        XCTAssertEqual(model.items[1].reactions.count(for: .strong), 0)
        XCTAssertEqual(model.writeError?.kind, .notSignedIn)
    }

    @MainActor
    func testOnlyOwnPostsCanBeDeleted() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: feed)
        let writer = RecordingWriter()
        let model = FeedModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        XCTAssertTrue(model.isMine(model.items[0]))
        XCTAssertFalse(model.isMine(model.items[1]))
        await model.delete(model.items[1])
        XCTAssertEqual(model.items.count, 2)
        await model.delete(model.items[0])
        XCTAssertEqual(model.items.map(\.id), ["p2"])
        XCTAssertEqual(writer.writes.map(\.request.path), ["/social/posts/p1"])
    }

    @MainActor
    func testFeedFallsBackToCacheOffline() async throws {
        let sender = StubSender()
        sender.respond("GET /social/feed", json: feed)
        let ctx = context(sender)
        let model = FeedModel(context: ctx, currentUserID: "me")
        await model.load()
        // Le réseau tombe : le second chargement rend le cache, marqué hors ligne.
        let offline = FeedModel(context: FadioContext(reader: ctx.reader, writer: RecordingWriter()), currentUserID: "me")
        sender.respond("GET /social/feed", status: 503, json: "{}")
        await offline.load()
        XCTAssertEqual(offline.items.count, 2)
        XCTAssertTrue(offline.state.isStale)
    }
}

final class YouCommentTests: XCTestCase {
    func testFlattenNestedAndFlatReplies() throws {
        let nested = try decode([SocialComment].self, """
        [{"id":"c1","content":"A","createdAt":"2026-12-17T08:00:00Z","replies":[
            {"id":"c3","content":"A2","createdAt":"2026-12-17T09:00:00Z"},
            {"id":"c2","content":"A1","createdAt":"2026-12-17T08:30:00Z","replies":[{"id":"c4","content":"A1a","createdAt":"2026-12-17T10:00:00Z"}]}
        ]},
         {"id":"c5","parentCommentId":"c9","content":"orpheline"},
         {"id":"c6","parentCommentId":"c5","content":"réponse à plat"}]
        """)
        let items = CommentThread.flatten(nested)
        XCTAssertEqual(items.map(\.id), ["c1", "c2", "c3", "c4", "c5", "c6"])
        XCTAssertEqual(items.map(\.depth), [0, 1, 1, 1, 0, 1])
    }

    @MainActor
    func testSendShowsPendingCommentThenReconciles() async throws {
        let sender = StubSender()
        sender.respond("GET /social/posts/p1/comments", json: "[]")
        let writer = RecordingWriter()
        let me = PersonRow(id: "me", name: "Moi")
        let model = CommentsModel(postID: "p1", context: context(sender, writer: writer), currentUser: me)
        await model.load()
        let sent = await model.send("  Bien joué  ")
        XCTAssertTrue(sent)
        XCTAssertEqual(model.items.map(\.content), ["Bien joué"])
        XCTAssertTrue(model.items[0].isPending)
        XCTAssertEqual(model.countDelta, 1)
        XCTAssertEqual(writer.writes.first?.request.path, "/social/posts/p1/comments")
        let empty = await model.send("   ")
        XCTAssertFalse(empty)

        sender.respond("GET /social/posts/p1/comments", json: """
        [{"id":"c1","author":{"id":"me"},"content":"Bien joué"}]
        """)
        await model.load()
        XCTAssertEqual(model.items.map(\.id), ["c1"])
        XCTAssertTrue(model.isMine(model.items[0]))
    }

    @MainActor
    func testReplyTargetsTopLevelCommentAndDeleteRemovesReplies() async throws {
        let sender = StubSender()
        sender.respond("GET /social/posts/p1/comments", json: """
        [{"id":"c1","author":{"id":"me"},"content":"A","replies":[{"id":"c2","author":{"id":"u2"},"content":"B"}]}]
        """)
        let writer = RecordingWriter()
        let model = CommentsModel(postID: "p1", context: context(sender, writer: writer), currentUser: PersonRow(id: "me"))
        await model.load()
        _ = await model.send("C", replyingTo: model.items[1])
        let body = try XCTUnwrap(writer.writes.first?.request.body)
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        XCTAssertEqual(object?["parentCommentId"] as? String, "c1")
        XCTAssertEqual(model.items.map(\.depth), [0, 1, 1])

        await model.delete(model.items[1])
        XCTAssertEqual(model.items.count, 3, "on ne supprime pas le commentaire d'un autre")
        await model.delete(model.items[0])
        XCTAssertTrue(model.items.isEmpty, "le parent part avec toutes ses réponses")
        XCTAssertEqual(writer.writes.last?.request.path, "/social/comments/c1")
    }
}

final class YouFriendsTests: XCTestCase {
    private func loadedModel(_ writer: RecordingWriter) async -> FriendsModel {
        let sender = StubSender()
        sender.respond("GET /social/friends", json: """
        {"friends":[{"friend":{"id":"u2","displayName":"Zoé"},"since":"2026-01-01"},{"user":{"id":"u3","displayName":"Ana"}}]}
        """)
        sender.respond("GET /social/friends/requests", json: """
        {"received":[{"id":"r1","from":{"id":"u4","displayName":"Max","username":"max"}}],
         "sent":[{"id":"r2","to":{"id":"u5","username":"lea"}}]}
        """)
        sender.respond("GET /social/users/search", json: """
        {"users":[{"id":"me","username":"moi"},{"id":"u2","username":"zoe"},{"id":"u4","username":"max"},{"id":"u9","username":"bob"}]}
        """)
        let model = await FriendsModel(context: context(sender, writer: writer), currentUserID: "me")
        await model.load()
        return model
    }

    @MainActor
    func testAcceptMovesRequestToFriendsSortedByName() async throws {
        let writer = RecordingWriter()
        let model = await loadedModel(writer)
        XCTAssertEqual(model.value.friends.map(\.name), ["Ana", "Zoé"])
        await model.accept(model.value.received[0])
        XCTAssertTrue(model.value.received.isEmpty)
        XCTAssertEqual(model.value.friends.map(\.name), ["Ana", "Max", "Zoé"])
        XCTAssertEqual(writer.writes.last?.request.path, "/social/friends/requests/r1/accept")
    }

    @MainActor
    func testDeclineRemoveAndBlock() async throws {
        let writer = RecordingWriter()
        let model = await loadedModel(writer)
        await model.decline(model.value.received[0])
        XCTAssertTrue(model.value.received.isEmpty)
        XCTAssertEqual(model.value.friends.count, 2, "refuser n'ajoute personne")
        await model.remove(model.value.friends[0])
        XCTAssertEqual(model.value.friends.map(\.id), ["u2"])
        await model.block(PersonRow(id: "u5"))
        XCTAssertTrue(model.value.sent.isEmpty)
        XCTAssertEqual(writer.writes.map(\.request.path), [
            "/social/friends/requests/r1/decline", "/social/friends/u3", "/social/friends/u5/block",
        ])
    }

    @MainActor
    func testFailedWriteRestoresState() async throws {
        let writer = RecordingWriter()
        let model = await loadedModel(writer)
        writer.failure = APIError(kind: .notSignedIn)
        await model.accept(model.value.received[0])
        XCTAssertEqual(model.value.received.count, 1)
        XCTAssertEqual(model.value.friends.count, 2)
        XCTAssertNotNil(model.writeError)
    }

    @MainActor
    func testSearchExcludesMeAndShowsRelations() async throws {
        let writer = RecordingWriter()
        let model = await loadedModel(writer)
        await model.search("a")
        XCTAssertEqual(model.searchResults, .idle, "deux caractères au moins")
        await model.search("bo")
        let results = try XCTUnwrap(model.searchResults.value)
        XCTAssertEqual(results.map(\.id), ["u2", "u4", "u9"])
        XCTAssertEqual(results.map { model.value.relation(to: $0) }, [.friend, .requestReceived, .none])
        await model.invite(results[2])
        XCTAssertEqual(model.value.relation(to: results[2]), .requestSent)
        let body = try XCTUnwrap(writer.writes.last?.request.body)
        XCTAssertEqual(String(decoding: body, as: UTF8.self), #"{"username":"bob"}"#)
    }
}

final class YouAchievementTests: XCTestCase {
    func testLeaderboardUsesServerRankOrValue() throws {
        let ranked = try decode([LeaderboardEntry].self, """
        [{"rank":2,"user":{"id":"b"},"value":10},{"rank":1,"user":{"id":"a"},"value":12}]
        """)
        XCTAssertEqual(LeaderboardOrdering.ranked(ranked).map(\.id), ["a", "b"])

        let unranked = try decode([LeaderboardEntry].self, """
        [{"user":{"id":"a"},"value":5},{"user":{"id":"b"},"value":9},{"user":{"id":"c"},"value":9},{"user":{"id":"d"}}]
        """)
        let result = LeaderboardOrdering.ranked(unranked)
        XCTAssertEqual(result.map(\.id), ["b", "c", "a", "d"])
        XCTAssertEqual(result.map(\.rank), [1, 1, 3, 4], "ex æquo au même rang")
    }

    func testBadgeMergeOrdersUnlockedThenProgress() throws {
        let catalog = try decode([Badge].self, """
        [{"key":"a","name":"A"},{"key":"b","name":"B","progress":0.5},{"key":"c","name":"C"},{"key":"d","name":"D","progress":0.9}]
        """)
        let mine = try decode([Badge].self, """
        [{"key":"c","unlockedAt":"2026-12-01T00:00:00Z"},{"key":"a","unlockedAt":"2026-12-10T00:00:00Z"},{"key":"z","name":"Hors catalogue","unlockedAt":"2026-11-01T00:00:00Z"}]
        """)
        let merged = BadgeMerge.merge(catalog: catalog, mine: mine)
        XCTAssertEqual(merged.map(\.id), ["a", "c", "z", "d", "b"])
        XCTAssertEqual(merged.first?.name, "A")
    }

    @MainActor
    func testObjectivesCreatePendingAndDelete() async throws {
        let sender = StubSender()
        sender.respond("GET /gamification/objectives", json: """
        {"objectives":[{"id":"o1","title":"3 séances","metric":"workouts_in_period","target":3,"current":3},{"id":"o2","title":"Eau","metric":"hydration_days_in_period","target":5,"current":2}]}
        """)
        let writer = RecordingWriter()
        let model = ObjectivesModel(context: context(sender, writer: writer))
        await model.load()
        XCTAssertEqual(model.completed.map(\.id), ["o1"])
        XCTAssertEqual(model.active.map(\.id), ["o2"])
        XCTAssertEqual(ObjectivesModel.progress(of: model.active[0]), 0.4)

        let invalid = await model.create(CreateObjectiveBody(title: "1RM", metric: .e1rmBestInPeriod, target: 100))
        XCTAssertFalse(invalid, "un objectif 1RM exige l'exercice")
        let created = await model.create(CreateObjectiveBody(title: "Pas", metric: .stepsDaysInPeriod, target: 5))
        XCTAssertTrue(created)
        XCTAssertEqual(model.pending.map(\.body.title), ["Pas"])

        await model.delete(model.active[0])
        XCTAssertTrue(model.active.isEmpty)
        XCTAssertEqual(writer.writes.map(\.request.path), ["/gamification/objectives", "/gamification/objectives/o2"])

        sender.respond("GET /gamification/objectives", json: """
        [{"id":"o3","title":"Pas","metric":"steps_days_in_period","target":5}]
        """)
        await model.load()
        XCTAssertTrue(model.pending.isEmpty, "confirmé par le serveur")
    }
}

final class YouTrendTests: XCTestCase {
    func testWeightPointsKeepOnePerDaySorted() throws {
        let entries = try decode([DayEntry].self, """
        [{"date":"2026-12-10","weight":"81,4"},{"date":"2026-12-01","weight":82},{"date":"2026-12-05"},{"date":"2026-12-10","weight":81.2}]
        """)
        let points = WeightSeries.points(from: entries)
        XCTAssertEqual(points.map(\.day.rawValue), ["2026-12-01", "2026-12-10"])
        XCTAssertEqual(points.last?.kg, 81.2)
    }

    func testWeeklyWorkoutsIncludeEmptyWeeksInProfileTimeZone() throws {
        let sessions = try decode([WorkoutSession].self, """
        [{"id":"1","entryDate":"2026-12-14","status":"completed"},
         {"id":"2","entryDate":"2026-12-16","status":"completed"},
         {"id":"3","entryDate":"2026-12-13","status":"completed"},
         {"id":"4","entryDate":"2026-12-15","status":"cancelled"},
         {"id":"5","entryDate":"2026-10-01","status":"completed"}]
        """)
        let counts = WeeklyWorkouts.counts(sessions, weeks: 3, context: context())
        XCTAssertEqual(counts.map(\.weekStart.rawValue), ["2026-11-30", "2026-12-07", "2026-12-14"])
        XCTAssertEqual(counts.map(\.count), [0, 1, 2])
    }

    @MainActor
    func testHomeLoadsBlocksIndependently() async throws {
        let sender = StubSender()
        sender.respond("GET /gamification/summary", json: #"{"level":4,"xp":350,"nextLevelXp":400,"levelStartXp":300,"streaks":{"logging":{"current":9,"best":12},"workouts":3}}"#)
        sender.respond("GET /social/notifications", json: #"[{"id":"n1"},{"id":"n2","read":true}]"#)
        // Pas de profil ni d'entrées : ces blocs échouent seuls.
        let model = YouHomeModel(context: context(sender))
        await model.load()
        XCTAssertEqual(model.gamification.value?.level, 4)
        XCTAssertEqual(model.mainStreak?.key, "logging")
        XCTAssertEqual(model.unreadNotifications, 1)
        XCTAssertNotNil(model.weight.error)
        XCTAssertNotNil(model.records.error, "les records échouent seuls aussi")
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertNil(model.firstError, "un bloc chargé suffit pour afficher l'écran")
    }
}
