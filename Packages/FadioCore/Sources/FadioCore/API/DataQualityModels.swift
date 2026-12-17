import Foundation

public enum DataQualityStatus: String, Codable, CaseIterable, Sendable {
    case open, resolved, snoozed
}

/// Une incohérence repérée par le serveur (pesée aberrante, journée vide…).
public struct DataQualityIssue: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `weight_outlier`, `empty_day`… (texte brut).
    public var type: String?
    public var severity: String?
    public var status: String?
    public var date: String?
    public var title: String?
    public var message: String?
    public var resolutionNote: String?
    public var snoozedUntil: String?
    public var createdAt: String?
    public var details: JSONValue?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "issueId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Incohérence sans id"))
        }
        self.id = id.rawValue
        type = c.loose(String.self, "type", "kind", "code", "rule")
        severity = c.loose(String.self, "severity", "level")
        status = c.loose(String.self, "status")
        date = c.loose(String.self, "date", "entryDate", "day")
        title = c.loose(String.self, "title", "label")
        message = c.loose(String.self, "message", "description", "details")
        resolutionNote = c.loose(String.self, "resolutionNote")
        snoozedUntil = c.loose(String.self, "snoozedUntil", "until")
        createdAt = c.loose(String.self, "createdAt", "detectedAt")
        details = c.loose(JSONValue.self, "data", "meta", "context", "evidence")
    }

    public var statusValue: DataQualityStatus? { status.flatMap(DataQualityStatus.init(rawValue:)) }
}

public struct ResolveIssueBody: Encodable, Equatable, Sendable {
    public var resolutionNote: String?

    public init(resolutionNote: String? = nil) {
        self.resolutionNote = resolutionNote
    }
}

public struct SnoozeIssueBody: Encodable, Equatable, Sendable {
    public var until: DayKey

    public init(until: DayKey) {
        self.until = until
    }
}
