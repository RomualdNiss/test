import Foundation

public enum DataQualityStatus: String, Codable, CaseIterable, Sendable {
    case open, resolved, snoozed
}

/// À qui s'adresse une incohérence (`audience` du serveur).
public enum DataQualityAudience: String, Sendable {
    /// Une saisie à vérifier, que seul l'utilisateur peut corriger (pesée aberrante…).
    case user
    /// Une suggestion douce (pesée ancienne, journée vide) : jamais une alerte.
    case hint
    /// L'affaire de l'app ou du serveur (synchro en retard) : l'utilisateur n'a rien à faire.
    case system
}

/// Une incohérence repérée par le serveur. Forme FitTrack :
/// `{ id, issueType, audience, severity, status, entityId, payload: { field, value, previousValue, previousDate, threshold, date, source } }`.
public struct DataQualityIssue: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `outlier_value`, `stale_weight`, `missing_sync`… (texte brut).
    public var type: String?
    /// Tel que le serveur le dit (nil pour un serveur plus ancien : voir `audienceValue`).
    public var audience: String?
    /// Ce que l'incohérence vise : un jour (`2026-12-12`) ou une intégration (`apple-health`).
    public var entityId: String?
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
        type = c.loose(String.self, "issueType", "type", "kind", "code", "rule")
        audience = c.loose(String.self, "audience")
        entityId = c.loose(String.self, "entityId")
        severity = c.loose(String.self, "severity", "level")
        status = c.loose(String.self, "status")
        date = c.loose(String.self, "date", "entryDate", "day")
        title = c.loose(String.self, "title", "label")
        message = c.loose(String.self, "message", "description", "details")
        resolutionNote = c.loose(String.self, "resolutionNote")
        snoozedUntil = c.loose(String.self, "snoozedUntil", "until")
        createdAt = c.loose(String.self, "createdAt", "detectedAt")
        details = c.loose(JSONValue.self, "payload", "data", "meta", "context", "evidence")
        if date == nil {
            // Le jour visé : dans les détails, sinon l'entité quand c'est une date.
            date = detailString("date") ?? entityId.flatMap { DayKey(String($0.prefix(10))) != nil ? $0 : nil }
        }
    }

    public var statusValue: DataQualityStatus? { status.flatMap(DataQualityStatus.init(rawValue:)) }

    /// À qui s'adresse l'incohérence. Sans `audience` (serveur ancien), d'après son type ; un type
    /// inconnu reste montré à l'utilisateur, pour ne rien cacher par erreur.
    public var audienceValue: DataQualityAudience {
        if let audience, let value = DataQualityAudience(rawValue: audience) { return value }
        switch type {
        case "stale_weight", "incomplete_day", "empty_day": return .hint
        case "missing_sync": return .system
        default: return .user
        }
    }

    /// Vrai si l'utilisateur doit la voir et peut la corriger.
    public var isUserFacing: Bool { audienceValue == .user }

    /// La mesure en cause : `weight`, `steps`, `kcalIn`, `hydration`…
    public var field: String? { detailString("field") }
    /// La valeur signalée (kg, pas, kcal, L).
    public var value: Double? { detailNumber("value") }
    /// La mesure voisine qui sert de comparaison (pesée précédente).
    public var previousValue: Double? { detailNumber("previousValue") }
    public var previousDate: String? { detailString("previousDate") }
    /// Le seuil franchi (pas, kcal, L par jour).
    public var threshold: Double? { detailNumber("threshold") }
    /// L'écart avec la mesure voisine (kg).
    public var delta: Double? { detailNumber("deltaKg") }
    /// D'où vient la donnée : `apple_health`, `manual`, `import`…
    public var source: String? { detailString("source") }

    private func detail(_ key: String) -> JSONValue? {
        guard case .object(let object)? = details else { return nil }
        return object[key]
    }

    private func detailString(_ key: String) -> String? {
        switch detail(key) {
        case .string(let text)? where !text.isEmpty: return text
        default: return nil
        }
    }

    private func detailNumber(_ key: String) -> Double? {
        switch detail(key) {
        case .number(let number)?: return number.isFinite ? number : nil
        case .string(let text)?: return Double(text)
        default: return nil
        }
    }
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
