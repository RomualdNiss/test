import XCTest
@testable import FadioCore

final class SocialModelsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONCoding.decoder.decode(T.self, from: Data(json.utf8))
    }

    // MARK: Listes

    func testFeedFromDocumentation() throws {
        let feed = try decode(LooseList<FeedItem>.self, #"{"items":[]}"#)
        XCTAssertEqual(feed.items, [])
    }

    func testNotificationsFromDocumentation() throws {
        let list = try decode(LooseList<SocialNotification>.self, #"{"notifications":[]}"#)
        XCTAssertTrue(list.items.isEmpty)
    }

    func testLooseListAcceptsBareArrayEmptyObjectAndUnknownKey() throws {
        XCTAssertEqual(try decode(LooseList<SocialUser>.self, #"[{"id":"u1","username":"sam"}]"#).items.map(\.id), ["u1"])
        XCTAssertEqual(try decode(LooseList<SocialUser>.self, #"{}"#).items, [])
        XCTAssertEqual(try decode(LooseList<SocialUser>.self, #"{"ok":true}"#).items, [])
        XCTAssertEqual(try decode(LooseList<SocialUser>.self, #"{"matches":[{"id":7}]}"#).items.map(\.id), ["7"])
    }

    func testLooseListDropsUnreadableItemsAndKeepsCursor() throws {
        let list = try decode(LooseList<SocialUser>.self, #"{"users":[{"id":"a"},{"nope":true},{"id":2}],"nextCursor":"c2","hasMore":true}"#)
        XCTAssertEqual(list.items.map(\.id), ["a", "2"])
        XCTAssertEqual(list.nextCursor, "c2")
        XCTAssertEqual(list.hasMore, true)
    }

    // MARK: Personnes

    func testSocialUserAliasesAndVisibility() throws {
        let user = try decode(SocialUser.self, #"{"userId":42,"username":"sam","name":"Sam D.","socialVisibility":"public"}"#)
        XCTAssertEqual(user.id, "42")
        XCTAssertEqual(user.shownName, "Sam D.")
        XCTAssertEqual(user.visibility, .public)
        let unknown = try decode(SocialUser.self, #"{"id":"x","socialVisibility":"secret"}"#)
        XCTAssertNil(unknown.visibility)
        XCTAssertNil(unknown.shownName)
    }

    func testFriendNestedOrFlat() throws {
        let nested = try decode(Friend.self, #"{"friend":{"id":"f1","username":"lea"},"since":"2026-11-01T10:00:00.000Z"}"#)
        XCTAssertEqual(nested.id, "f1")
        XCTAssertEqual(nested.since, "2026-11-01T10:00:00.000Z")
        let flat = try decode(Friend.self, #"{"id":"f2","username":"max"}"#)
        XCTAssertEqual(flat.user.username, "max")
    }

    func testFriendRequestsKeyedForm() throws {
        let requests = try decode(FriendRequests.self, #"{"received":[{"id":"r1","from":{"id":"u1","username":"sam"}}],"sent":[{"id":"r2","to":{"id":"u2"}}]}"#)
        XCTAssertEqual(requests.received.map(\.id), ["r1"])
        XCTAssertEqual(requests.sent.map(\.id), ["r2"])
        XCTAssertEqual(requests.received.first?.otherUser(direction: .received)?.username, "sam")
        XCTAssertEqual(requests.sent.first?.otherUser(direction: .sent)?.id, "u2")
    }

    func testFriendRequestsFlatListSplitByDirection() throws {
        let requests = try decode(FriendRequests.self, #"{"requests":[{"id":"r1","direction":"incoming"},{"id":"r2","direction":"outgoing"},{"id":"r3","direction":"???"}]}"#)
        XCTAssertEqual(requests.received.map(\.id), ["r1"])
        XCTAssertEqual(requests.sent.map(\.id), ["r2"])
    }

    func testFriendRequestsEmptyObject() throws {
        let requests = try decode(FriendRequests.self, #"{}"#)
        XCTAssertEqual(requests, FriendRequests())
    }

    func testActivitySummaryKeepsRaw() throws {
        let summary = try decode(FriendActivitySummary.self, #"{"user":{"id":"u1"},"workoutsCount":12,"currentStreak":4,"other":{"x":1}}"#)
        XCTAssertEqual(summary.workoutsCount, 12)
        XCTAssertEqual(summary.currentStreak, 4)
        XCTAssertEqual(summary.user?.id, "u1")
        guard case .object(let raw) = summary.raw else { return XCTFail("raw doit être un objet") }
        XCTAssertNotNil(raw["other"])
        XCTAssertNotNil(try? decode(FriendActivitySummary.self, #"{}"#))
    }

    // MARK: Réactions

    func testReactionsBothShapes() throws {
        let dict = try decode(ReactionSummary.self, #"{"counts":{"fire":3,"like":1},"mine":["fire"]}"#)
        XCTAssertEqual(dict.count(for: .fire), 3)
        XCTAssertTrue(dict.isMine(.fire))
        XCTAssertEqual(dict.total, 4)
        let rows = try decode(ReactionSummary.self, #"[{"type":"strong","count":2,"reactedByMe":true},{"type":"like","count":5}]"#)
        XCTAssertEqual(rows.count(for: .strong), 2)
        XCTAssertEqual(rows.count(for: .like), 5)
        XCTAssertEqual(rows.mine, ["strong"])
    }

    func testReactionToggleIsOptimisticAndReversible() throws {
        XCTAssertEqual(ReactionSummary().choices, [.like, .fire, .strong], "Un ancien serveur refuse « rapide »")
        let recent = try decode(ReactionSummary.self, #"{"byType":{"fast":2},"mine":["fast"],"types":["like","fire","strong","fast"]}"#)
        XCTAssertEqual(recent.choices, [.like, .fire, .strong, .fast])
        XCTAssertEqual(recent.myReaction, .fast)
        let start = ReactionSummary(counts: ["fire": 1], mine: [])
        let on = start.toggling(.fire)
        XCTAssertEqual(on.count(for: .fire), 2)
        XCTAssertTrue(on.isMine(.fire))
        let off = on.toggling(.fire)
        XCTAssertEqual(off.count(for: .fire), 1)
        XCTAssertFalse(off.isMine(.fire))
        XCTAssertEqual(ReactionSummary(counts: [:], mine: ["like"]).toggling(.like).count(for: .like), 0)
        // Une seule réaction par personne : changer retire l'ancienne.
        let mine = ReactionSummary(counts: ["like": 3, "fire": 1], mine: ["like"])
        XCTAssertEqual(mine.myReaction, .like)
        XCTAssertEqual(mine.total, 4)
        XCTAssertEqual(mine.toggles(toReach: .fire), [.like, .fire])
        XCTAssertEqual(mine.toggles(toReach: nil), [.like])
        XCTAssertEqual(mine.toggles(toReach: .like), [])
        XCTAssertEqual(ReactionSummary().toggles(toReach: .like), [.like])
        let changed = mine.toggles(toReach: .fire).reduce(mine) { $0.toggling($1) }
        XCTAssertEqual(changed.myReaction, .fire)
        XCTAssertEqual(changed.total, 4)
    }

    // MARK: Publications, fil, commentaires

    func testPostWithWorkout() throws {
        let post = try decode(SocialPost.self, #"{"id":"p1","author":{"id":"u1","username":"sam"},"content":"Séance terminée 💪","visibility":"friends","mediaUrls":[],"commentCount":2,"reactions":{"counts":{"fire":1},"mine":[]},"workout":{"sessionId":"s1","name":"Push","totalVolumeKg":5320.5,"prCount":1,"energy":{"activeCalories":410}}}"#)
        XCTAssertEqual(post.visibilityValue, .friends)
        XCTAssertEqual(post.author?.username, "sam")
        XCTAssertEqual(post.workout?.sessionId, "s1")
        XCTAssertEqual(post.workout?.activeCalories, 410)
        XCTAssertEqual(post.reactions.count(for: .fire), 1)
        XCTAssertEqual(post.commentCount, 2)
    }

    func testPostMinimal() throws {
        let post = try decode(SocialPost.self, #"{"id":9}"#)
        XCTAssertEqual(post.id, "9")
        XCTAssertEqual(post.mediaUrls, [])
        XCTAssertEqual(post.reactions.total, 0)
        XCTAssertNil(post.visibilityValue)
    }

    func testFeedItemNestedPostAndFlat() throws {
        let nested = try decode(FeedItem.self, #"{"id":"f1","type":"post","createdAt":"2026-12-16T18:30:00.000Z","post":{"id":"p1","content":"Hello"}}"#)
        XCTAssertEqual(nested.postId, "p1")
        XCTAssertEqual(nested.type, "post")
        let flat = try decode(FeedItem.self, #"{"id":"p2","content":"Flat","user":{"id":"u3"}}"#)
        XCTAssertEqual(flat.postId, "p2")
        XCTAssertEqual(flat.author?.id, "u3")
    }

    func testSharedWorkoutDetailWrappedOrBare() throws {
        let wrapped = try decode(SharedWorkoutDetail.self, #"{"workout":{"id":"s1","name":"Jambes","exercises":[{"name":"Squat","sets":[{"reps":5,"weightKg":120},{"reps":5,"weightKg":125,"setType":"working"}]}]}}"#)
        XCTAssertEqual(wrapped.name, "Jambes")
        XCTAssertEqual(wrapped.exercises.first?.sets.count, 2)
        XCTAssertEqual(wrapped.exercises.first?.sets.last?.weightKg, 125)
        let bare = try decode(SharedWorkoutDetail.self, #"{"id":"s2","exercises":[]}"#)
        XCTAssertEqual(bare.id, "s2")
        XCTAssertNotNil(try? decode(SharedWorkoutDetail.self, #"{}"#))
    }

    func testCommentWithReplies() throws {
        let comment = try decode(SocialComment.self, #"{"id":"c1","postId":"p1","content":"Bravo !","author":{"id":"u1"},"replies":[{"id":"c2","parentCommentId":"c1","content":"Merci"}]}"#)
        XCTAssertEqual(comment.replies.map(\.id), ["c2"])
        XCTAssertEqual(comment.replies.first?.parentCommentId, "c1")
    }

    func testServerEnvelopes() throws {
        let notification = try decode(SocialNotification.self, #"{"id":"n","relatedUser":{"id":"u"},"payload":{"postId":"p","commentId":"c"}}"#)
        XCTAssertEqual(notification.actor?.id, "u")
        XCTAssertEqual(notification.postId, "p")
        XCTAssertEqual(notification.commentId, "c")
        let feed = try decode(FeedItem.self, #"{"id":"event:1","type":"achievement","title":"Record"}"#)
        XCTAssertEqual(feed.content, "Record")
        let summary = try decode(ReactionSummary.self, #"{"total":2,"byType":{"fire":2},"mine":["fire"]}"#)
        XCTAssertEqual(summary.count(for: .fire), 2)
    }

    func testNotificationReadState() throws {
        let unread = try decode(SocialNotification.self, #"{"id":"n1","type":"friend_request","actor":{"id":"u1"},"readAt":null}"#)
        XCTAssertFalse(unread.isRead)
        XCTAssertEqual(unread.actor?.id, "u1")
        XCTAssertTrue(try decode(SocialNotification.self, #"{"id":"n2","readAt":"2026-12-16T10:00:00Z"}"#).isRead)
        XCTAssertTrue(try decode(SocialNotification.self, #"{"id":"n3","read":true}"#).isRead)
    }

    // MARK: Pagination par `before`

    private struct Item: Equatable { let id: Int; let at: String? }

    func testNextBeforeOnlyWhenPageIsFull() {
        let page = [Item(id: 1, at: "t3"), Item(id: 2, at: "t2")]
        XCTAssertEqual(BeforePagination.nextBefore(after: page, limit: 2, timestamp: \.at), "t2")
        XCTAssertNil(BeforePagination.nextBefore(after: page, limit: 3, timestamp: \.at))
        XCTAssertNil(BeforePagination.nextBefore(after: [Item](), limit: 2, timestamp: \.at))
        XCTAssertNil(BeforePagination.nextBefore(after: [Item(id: 1, at: nil)], limit: 1, timestamp: \.at))
        XCTAssertNil(BeforePagination.nextBefore(after: page, limit: 0, timestamp: \.at))
    }

    func testAppendingDeduplicates() {
        let existing = [Item(id: 1, at: "a"), Item(id: 2, at: "b")]
        let page = [Item(id: 2, at: "b"), Item(id: 3, at: "c"), Item(id: 3, at: "c")]
        XCTAssertEqual(BeforePagination.appending(page, to: existing, id: \.id).map(\.id), [1, 2, 3])
    }
}
