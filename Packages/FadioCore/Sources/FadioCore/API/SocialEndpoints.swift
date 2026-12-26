import Foundation

/// Routes du social. Visibilité, réactions et signalements sont typés ; les identifiants sont
/// encodés dans le chemin.
public extension Endpoints {
    private static func id(_ raw: String) -> String { PathSegment.encode(raw) }

    private static func page(before: String?, limit: Int?) -> [String: String] {
        var query: [String: String] = [:]
        if let before { query["before"] = before }
        if let limit { query["limit"] = String(limit) }
        return query
    }

    // MARK: Personnes

    /// `GET /social/users/search` → `LooseList<SocialUser>`.
    static func searchUsers(query: String, limit: Int? = nil) -> APIRequest {
        var params = ["q": query]
        if let limit { params["limit"] = String(limit) }
        return .get("/social/users/search", query: params)
    }

    /// `GET /social/users/:userId/activity-summary` → `FriendActivitySummary`.
    static func friendActivitySummary(userId: String) -> APIRequest {
        .get("/social/users/\(id(userId))/activity-summary")
    }

    // MARK: Fil et publications

    /// `GET /social/feed` → `LooseList<FeedItem>`. `before` : horodatage du dernier élément reçu.
    static func socialFeed(before: String? = nil, limit: Int? = nil) -> APIRequest {
        .get("/social/feed", query: page(before: before, limit: limit))
    }

    /// `GET /social/posts` (les miennes, ou celles de `userId`) → `LooseList<SocialPost>`.
    static func socialPosts(userId: String? = nil, before: String? = nil, limit: Int? = nil) -> APIRequest {
        var query = page(before: before, limit: limit)
        if let userId { query["userId"] = userId }
        return .get("/social/posts", query: query)
    }

    static func createPost(_ body: CreatePostBody) throws -> APIRequest {
        try .write(.post, "/social/posts", json: body)
    }

    static func updatePost(id postId: String, _ body: UpdatePostBody) throws -> APIRequest {
        try .write(.patch, "/social/posts/\(id(postId))", json: body)
    }

    static func deletePost(id postId: String) -> APIRequest {
        .write(.delete, "/social/posts/\(id(postId))")
    }

    /// `GET /social/posts/:postId/workout` → `SharedWorkoutDetail` (lecture seule).
    static func postWorkout(postId: String) -> APIRequest {
        .get("/social/posts/\(id(postId))/workout")
    }

    /// Partage une séance terminée dans le fil.
    static func shareWorkout(sessionId: String, _ body: ShareWorkoutBody = ShareWorkoutBody()) throws -> APIRequest {
        try .write(.post, "/social/workouts/\(id(sessionId))/share", json: body)
    }

    // MARK: Commentaires

    /// `GET /social/posts/:postId/comments` → `LooseList<SocialComment>`.
    static func postComments(postId: String, before: String? = nil, limit: Int? = nil) -> APIRequest {
        .get("/social/posts/\(id(postId))/comments", query: page(before: before, limit: limit))
    }

    static func createComment(postId: String, _ body: CreateCommentBody) throws -> APIRequest {
        try .write(.post, "/social/posts/\(id(postId))/comments", json: body)
    }

    static func updateComment(id commentId: String, content: String) throws -> APIRequest {
        try .write(.patch, "/social/comments/\(id(commentId))", json: ["content": content])
    }

    static func deleteComment(id commentId: String) -> APIRequest {
        .write(.delete, "/social/comments/\(id(commentId))")
    }

    // MARK: Réactions

    static func reactToPost(postId: String, _ reaction: ReactionType) throws -> APIRequest {
        try .write(.post, "/social/posts/\(id(postId))/reactions", json: ["reactionType": reaction.rawValue])
    }

    static func removePostReaction(postId: String, _ reaction: ReactionType) -> APIRequest {
        .write(.delete, "/social/posts/\(id(postId))/reactions/\(reaction.rawValue)")
    }

    static func reactToComment(commentId: String, _ reaction: ReactionType) throws -> APIRequest {
        try .write(.post, "/social/comments/\(id(commentId))/reactions", json: ["reactionType": reaction.rawValue])
    }

    static func removeCommentReaction(commentId: String, _ reaction: ReactionType) -> APIRequest {
        .write(.delete, "/social/comments/\(id(commentId))/reactions/\(reaction.rawValue)")
    }

    // MARK: Amis

    /// `GET /social/friends` → `LooseList<Friend>`.
    static func friends() -> APIRequest { .get("/social/friends") }

    /// `GET /social/friends/requests` → `FriendRequests`.
    static func friendRequests() -> APIRequest { .get("/social/friends/requests") }

    static func sendFriendRequest(username: String) throws -> APIRequest {
        try .write(.post, "/social/friends/requests", json: ["username": username])
    }

    static func acceptFriendRequest(id requestId: String) -> APIRequest {
        .write(.post, "/social/friends/requests/\(id(requestId))/accept")
    }

    static func declineFriendRequest(id requestId: String) -> APIRequest {
        .write(.post, "/social/friends/requests/\(id(requestId))/decline")
    }

    /// Rappelle une demande envoyée et restée sans réponse (seulement si `FriendRequest.canRemind`).
    static func remindFriendRequest(id requestId: String) -> APIRequest {
        .write(.post, "/social/friends/requests/\(id(requestId))/remind")
    }

    static func removeFriend(userId: String) -> APIRequest {
        .write(.delete, "/social/friends/\(id(userId))")
    }

    static func blockUser(userId: String) -> APIRequest {
        .write(.post, "/social/friends/\(id(userId))/block")
    }

    // MARK: Notifications

    /// `GET /social/notifications` → `LooseList<SocialNotification>`.
    static func socialNotifications(unreadOnly: Bool = false, before: String? = nil, limit: Int? = nil) -> APIRequest {
        var query = page(before: before, limit: limit)
        if unreadOnly { query["unreadOnly"] = "1" }
        return .get("/social/notifications", query: query)
    }

    static func markNotificationRead(id notificationId: String) -> APIRequest {
        .write(.post, "/social/notifications/\(id(notificationId))/read")
    }

    static func markAllNotificationsRead() -> APIRequest {
        .write(.post, "/social/notifications/read-all")
    }

    // MARK: Signalement

    static func report(_ body: ReportBody) throws -> APIRequest {
        try .write(.post, "/social/reports", json: body)
    }
}
