import Foundation

public enum InsightPeriodType: String, Codable, CaseIterable, Sendable {
    case weekly, monthly
}

/// Un bilan du coach (hebdomadaire ou mensuel). La forme n'est pas documentée : tout est optionnel,
/// et la réponse brute est gardée pour afficher les chiffres que l'app ne connaît pas encore.
public struct Insight: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var periodType: String?
    public var periodStart: String?
    public var periodEnd: String?
    public var title: String?
    /// Le texte rédigé par le coach IA ; absent sans clé OpenAI (le bilan reste chiffré).
    public var text: String?
    /// Points clés, s'il y en a.
    public var highlights: [String]
    public var generatedAt: String?
    /// Les chiffres du bilan, tels que le serveur les donne.
    public var metrics: JSONValue?
    public var raw: JSONValue

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        raw = (try? JSONValue(from: decoder)) ?? .null
        periodType = c.loose(String.self, "periodType", "period", "type")
        periodStart = c.loose(String.self, "periodStart", "startDate", "from")
        periodEnd = c.loose(String.self, "periodEnd", "endDate", "to")
        id = c.looseID("id", "insightId")?.rawValue
            ?? [periodType, periodStart].compactMap { $0 }.joined(separator: ":")
        title = c.loose(String.self, "title", "headline")
        text = c.loose(String.self, "text", "summary", "content", "narrative", "body", "message")
        highlights = c.loose([String].self, "highlights", "bullets", "keyPoints", "tips") ?? []
        generatedAt = c.loose(String.self, "generatedAt", "createdAt", "updatedAt")
        metrics = c.loose(JSONValue.self, "metrics", "stats", "data", "numbers")
    }

    public var periodTypeValue: InsightPeriodType? { periodType.flatMap(InsightPeriodType.init(rawValue:)) }
    /// Vrai quand le bilan n'a que des chiffres (pas de clé OpenAI côté compte).
    public var hasNarrative: Bool { !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Réponse de `POST /insights/generate` : le bilan, posé tel quel ou sous `insight`.
public struct GeneratedInsight: Decodable, Equatable, Sendable {
    public var insight: Insight?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        if let nested = c.loose(Insight.self, "insight", "data", "result") {
            insight = nested
        } else {
            let direct = try? Insight(from: decoder)
            // Une réponse `{ok:true}` seule n'est pas un bilan.
            insight = (direct?.periodStart != nil || direct?.text != nil || c.contains(LooseKey("id"))) ? direct : nil
        }
    }
}

public struct GenerateInsightBody: Encodable, Equatable, Sendable {
    public var periodType: InsightPeriodType
    public var periodStart: DayKey

    public init(periodType: InsightPeriodType, periodStart: DayKey) {
        self.periodType = periodType
        self.periodStart = periodStart
    }
}
