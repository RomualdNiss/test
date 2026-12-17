import Foundation

public extension Endpoints {
    /// `GET /data-quality/issues` → `LooseList<DataQualityIssue>`.
    /// `refresh: false` lit sans recalculer (le serveur recalcule par défaut) ; `days` va jusqu'à 180.
    static func dataQualityIssues(status: DataQualityStatus? = nil, severity: String? = nil, days: Int? = nil,
                                  refresh: Bool? = nil, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        if let status { query["status"] = status.rawValue }
        if let severity { query["severity"] = severity }
        if let days { query["days"] = String(min(max(days, 1), 180)) }
        if let refresh { query["refresh"] = refresh ? "true" : "false" }
        if let limit { query["limit"] = String(limit) }
        return .get("/data-quality/issues", query: query)
    }

    static func refreshDataQuality() -> APIRequest {
        .write(.post, "/data-quality/refresh")
    }

    static func resolveDataQualityIssue(id issueId: String, note: String? = nil) throws -> APIRequest {
        try .write(.post, "/data-quality/issues/\(PathSegment.encode(issueId))/resolve", json: ResolveIssueBody(resolutionNote: note))
    }

    static func snoozeDataQualityIssue(id issueId: String, until: DayKey) throws -> APIRequest {
        try .write(.post, "/data-quality/issues/\(PathSegment.encode(issueId))/snooze", json: SnoozeIssueBody(until: until))
    }
}
