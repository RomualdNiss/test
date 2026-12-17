import Foundation

public extension Endpoints {
    /// `GET /gamification/summary` → `GamificationSummary`.
    static func gamificationSummary() -> APIRequest { .get("/gamification/summary") }

    /// `GET /gamification/badges/catalog` → `LooseList<Badge>`.
    static func badgeCatalog() -> APIRequest { .get("/gamification/badges/catalog") }

    /// `GET /gamification/badges/me` → `LooseList<Badge>`.
    static func myBadges() -> APIRequest { .get("/gamification/badges/me") }

    /// `GET /gamification/unlocks/recent` → `LooseList<BadgeUnlock>`.
    static func recentUnlocks(days: Int? = nil, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        if let days { query["days"] = String(days) }
        if let limit { query["limit"] = String(limit) }
        return .get("/gamification/unlocks/recent", query: query)
    }

    /// `GET /gamification/leaderboard` → `LooseList<LeaderboardEntry>`.
    static func leaderboard(metric: String? = nil, days: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        if let metric { query["metric"] = metric }
        if let days { query["days"] = String(days) }
        return .get("/gamification/leaderboard", query: query)
    }

    /// `GET /gamification/objectives` → `LooseList<PerformanceObjective>`.
    static func objectives() -> APIRequest { .get("/gamification/objectives") }

    static func createObjective(_ body: CreateObjectiveBody) throws -> APIRequest {
        try .write(.post, "/gamification/objectives", json: body)
    }

    static func deleteObjective(id objectiveId: String) -> APIRequest {
        .write(.delete, "/gamification/objectives/\(PathSegment.encode(objectiveId))")
    }
}
