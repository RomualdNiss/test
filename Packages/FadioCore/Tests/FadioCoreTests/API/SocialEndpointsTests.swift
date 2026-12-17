import XCTest
@testable import FadioCore

final class SocialEndpointsTests: XCTestCase {
    private func body(_ request: APIRequest) -> String {
        String(decoding: request.body ?? Data(), as: UTF8.self)
    }

    private func assertWrite(_ request: APIRequest, _ method: HTTPMethod, _ path: String, body expected: String? = nil,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(request.method, method, file: file, line: line)
        XCTAssertEqual(request.path, path, file: file, line: line)
        XCTAssertNotNil(request.idempotencyKey, "une écriture porte une clé d'idempotence", file: file, line: line)
        if let expected {
            XCTAssertEqual(body(request), expected, file: file, line: line)
        } else {
            XCTAssertNil(request.body, file: file, line: line)
        }
    }

    func testPeopleRoutes() {
        let search = Endpoints.searchUsers(query: "sam", limit: 10)
        XCTAssertEqual(search.method, .get)
        XCTAssertEqual(search.path, "/social/users/search")
        XCTAssertEqual(search.query, ["q": "sam", "limit": "10"])
        XCTAssertEqual(Endpoints.searchUsers(query: "a").query, ["q": "a"])
        XCTAssertEqual(Endpoints.friendActivitySummary(userId: "u1").path, "/social/users/u1/activity-summary")
    }

    func testFeedAndPostsReads() {
        XCTAssertEqual(Endpoints.socialFeed().query, [:])
        let feed = Endpoints.socialFeed(before: "2026-12-16T18:30:00.000Z", limit: 20)
        XCTAssertEqual(feed.path, "/social/feed")
        XCTAssertEqual(feed.query, ["before": "2026-12-16T18:30:00.000Z", "limit": "20"])
        let posts = Endpoints.socialPosts(userId: "u1", before: "t", limit: 5)
        XCTAssertEqual(posts.path, "/social/posts")
        XCTAssertEqual(posts.query, ["userId": "u1", "before": "t", "limit": "5"])
        XCTAssertEqual(Endpoints.postWorkout(postId: "p1").path, "/social/posts/p1/workout")
    }

    func testPostWritesFromDocumentation() throws {
        assertWrite(try Endpoints.createPost(CreatePostBody(content: "Séance terminée 💪")), .post, "/social/posts",
                    body: #"{"content":"Séance terminée 💪","mediaUrls":[],"visibility":"friends"}"#)
        assertWrite(try Endpoints.updatePost(id: "p1", UpdatePostBody(visibility: .private)), .patch, "/social/posts/p1",
                    body: #"{"visibility":"private"}"#)
        assertWrite(Endpoints.deletePost(id: "p1"), .delete, "/social/posts/p1")
        assertWrite(try Endpoints.shareWorkout(sessionId: "s1", ShareWorkoutBody(visibility: .friends, note: "Nouveau record au squat")),
                    .post, "/social/workouts/s1/share", body: #"{"note":"Nouveau record au squat","visibility":"friends"}"#)
    }

    func testCommentRoutes() throws {
        let read = Endpoints.postComments(postId: "p1", before: "t", limit: 30)
        XCTAssertEqual(read.path, "/social/posts/p1/comments")
        XCTAssertEqual(read.query, ["before": "t", "limit": "30"])
        assertWrite(try Endpoints.createComment(postId: "p1", CreateCommentBody(content: "Bravo !")), .post, "/social/posts/p1/comments",
                    body: #"{"content":"Bravo !","parentCommentId":null}"#)
        assertWrite(try Endpoints.createComment(postId: "p1", CreateCommentBody(content: "Merci", parentCommentId: "c1")), .post,
                    "/social/posts/p1/comments", body: #"{"content":"Merci","parentCommentId":"c1"}"#)
        assertWrite(try Endpoints.updateComment(id: "c1", content: "Bravo !!"), .patch, "/social/comments/c1", body: #"{"content":"Bravo !!"}"#)
        assertWrite(Endpoints.deleteComment(id: "c1"), .delete, "/social/comments/c1")
    }

    func testReactionRoutes() throws {
        assertWrite(try Endpoints.reactToPost(postId: "p1", .fire), .post, "/social/posts/p1/reactions", body: #"{"reactionType":"fire"}"#)
        assertWrite(Endpoints.removePostReaction(postId: "p1", .fire), .delete, "/social/posts/p1/reactions/fire")
        assertWrite(try Endpoints.reactToComment(commentId: "c1", .like), .post, "/social/comments/c1/reactions", body: #"{"reactionType":"like"}"#)
        assertWrite(Endpoints.removeCommentReaction(commentId: "c1", .strong), .delete, "/social/comments/c1/reactions/strong")
    }

    func testFriendRoutes() throws {
        XCTAssertEqual(Endpoints.friends().path, "/social/friends")
        XCTAssertEqual(Endpoints.friendRequests().path, "/social/friends/requests")
        assertWrite(try Endpoints.sendFriendRequest(username: "sam"), .post, "/social/friends/requests", body: #"{"username":"sam"}"#)
        assertWrite(Endpoints.acceptFriendRequest(id: "r1"), .post, "/social/friends/requests/r1/accept")
        assertWrite(Endpoints.declineFriendRequest(id: "r1"), .post, "/social/friends/requests/r1/decline")
        assertWrite(Endpoints.removeFriend(userId: "u2"), .delete, "/social/friends/u2")
        assertWrite(Endpoints.blockUser(userId: "u2"), .post, "/social/friends/u2/block")
    }

    func testNotificationRoutes() {
        XCTAssertEqual(Endpoints.socialNotifications().query, [:])
        let unread = Endpoints.socialNotifications(unreadOnly: true, before: "t", limit: 50)
        XCTAssertEqual(unread.path, "/social/notifications")
        XCTAssertEqual(unread.query, ["unreadOnly": "1", "before": "t", "limit": "50"])
        assertWrite(Endpoints.markNotificationRead(id: "n1"), .post, "/social/notifications/n1/read")
        assertWrite(Endpoints.markAllNotificationsRead(), .post, "/social/notifications/read-all")
    }

    func testReportFromDocumentation() throws {
        assertWrite(try Endpoints.report(ReportBody(entityType: .post, entityId: "uuid", reason: .spam, details: "")), .post, "/social/reports",
                    body: #"{"details":"","entityId":"uuid","entityType":"post","reason":"spam"}"#)
    }

    func testIdentifiersAreEncodedInPaths() {
        XCTAssertEqual(Endpoints.deletePost(id: "a/b?c#d").path, "/social/posts/a%2Fb%3Fc%23d")
        XCTAssertEqual(Endpoints.removeFriend(userId: "x y").path, "/social/friends/x%20y")
    }

    func testEachWriteGetsItsOwnKey() {
        XCTAssertNotEqual(Endpoints.deletePost(id: "p").idempotencyKey, Endpoints.deletePost(id: "p").idempotencyKey)
    }
}
