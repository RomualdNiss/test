import Foundation

public extension Endpoints {
    /// `GET /insights` → `LooseList<Insight>`.
    static func insights(periodType: InsightPeriodType? = nil, periodStart: DayKey? = nil, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        if let periodType { query["periodType"] = periodType.rawValue }
        if let periodStart { query["periodStart"] = periodStart.rawValue }
        if let limit { query["limit"] = String(limit) }
        return .get("/insights", query: query)
    }

    /// `POST /insights/generate` → `GeneratedInsight`.
    static func generateInsight(periodType: InsightPeriodType, periodStart: DayKey) throws -> APIRequest {
        try .write(.post, "/insights/generate", json: GenerateInsightBody(periodType: periodType, periodStart: periodStart))
    }
}
