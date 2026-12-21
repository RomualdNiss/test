import Foundation

// Objectifs du mois, lus en entier (lot Profil de la refonte).
// `MonthGoalItem` (DayModels, domaine Aujourd'hui) n'expose que le titre et « fait » ; le profil a
// besoin de la priorité, du type (check / number / auto), de la métrique, de la cible et du bilan.
// Même route (`GET /month-goals`, `PATCH /month-goals/:month`), forme complète du serveur
// (src/lib/monthGoals.js du backend de référence). Décodage tolérant : un champ inconnu ne casse rien.

/// Un objectif du mois, tous champs gardés : le PATCH remplace la liste entière.
public struct MonthGoal: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Non chiffré : atteint / partiel / pas atteint, dit par l'utilisateur.
        case check
        /// Chiffré, mesuré hors de l'app : on saisit le résultat.
        case number
        /// Chiffré et mesuré par l'app (séances, pas moyens, poids de fin…).
        case auto
    }

    public enum Priority: String, CaseIterable, Sendable { case primary, secondary, bonus }
    public enum Outcome: String, CaseIterable, Sendable { case achieved, partial, missed }
    public enum Direction: String, CaseIterable, Sendable { case atLeast, atMost }

    public var id: String
    public var title: String
    /// Textes bruts du serveur (valeurs inconnues tolérées) ; lire les propriétés typées plus bas.
    public var priority: String?
    public var type: String?
    public var metric: String?
    public var target: Double?
    public var unit: String?
    public var direction: String?
    public var outcome: String?
    public var value: Double?
    public var note: String?

    public init(id: String, title: String, priority: Priority = .bonus, kind: Kind = .check, metric: String? = nil,
                target: Double? = nil, unit: String? = nil, direction: Direction? = nil, outcome: Outcome? = nil,
                value: Double? = nil, note: String? = nil) {
        self.id = id
        self.title = title
        self.priority = priority.rawValue
        self.type = kind.rawValue
        self.metric = metric
        self.target = target
        self.unit = unit
        self.direction = direction?.rawValue
        self.outcome = outcome?.rawValue
        self.value = value
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        let title = c.loose(String.self, "title", "label", "text", "name") ?? ""
        let type = c.loose(String.self, "type")
        guard !title.isEmpty || type == "auto" else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Objectif du mois sans titre"))
        }
        self.title = title
        self.type = type
        id = c.looseID("id")?.rawValue ?? "title-\(title)"
        priority = c.loose(String.self, "priority")
        metric = c.loose(String.self, "metric")
        target = c.looseDouble("target")
        unit = c.loose(String.self, "unit")
        direction = c.loose(String.self, "direction")
        var outcome = c.loose(String.self, "outcome")
        if outcome == nil, c.loose(Bool.self, "done", "completed", "achieved") == true { outcome = Outcome.achieved.rawValue }
        self.outcome = outcome
        value = c.looseDouble("value")
        note = c.loose(String.self, "note")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: LooseKey.self)
        try c.encode(id, forKey: LooseKey("id"))
        try c.encode(title, forKey: LooseKey("title"))
        try c.encodeIfPresent(priority, forKey: LooseKey("priority"))
        try c.encodeIfPresent(type, forKey: LooseKey("type"))
        try c.encodeIfPresent(metric, forKey: LooseKey("metric"))
        try c.encodeIfPresent(target, forKey: LooseKey("target"))
        try c.encodeIfPresent(unit, forKey: LooseKey("unit"))
        try c.encodeIfPresent(direction, forKey: LooseKey("direction"))
        try c.encodeIfPresent(outcome, forKey: LooseKey("outcome"))
        try c.encodeIfPresent(value, forKey: LooseKey("value"))
        try c.encodeIfPresent(note, forKey: LooseKey("note"))
    }

    /// Le type ; un ancien objectif sans type mais avec une cible compte comme « number ».
    public var kind: Kind {
        if let type, let kind = Kind(rawValue: type) { return kind }
        return target == nil ? .check : .number
    }

    public var priorityValue: Priority { priority.flatMap(Priority.init(rawValue:)) ?? .bonus }
    public var outcomeValue: Outcome? { outcome.flatMap(Outcome.init(rawValue:)) }

    /// Le sens : celui donné, sinon « au plus » pour le poids de fin et l'apport moyen, « au moins » ailleurs.
    public var directionValue: Direction {
        if let direction, let value = Direction(rawValue: direction) { return value }
        return metric == "weightEnd" || metric == "kcalInAvg" ? .atMost : .atLeast
    }
}

/// La fiche d'un mois : ses objectifs, et l'état du bilan.
public struct MonthGoalDocument: Decodable, Equatable, Sendable {
    public var month: MonthKey?
    public var goals: [MonthGoal]
    public var reviewedAt: String?
    public var planSkipped: Bool

    public init(month: MonthKey?, goals: [MonthGoal] = [], reviewedAt: String? = nil, planSkipped: Bool = false) {
        self.month = month
        self.goals = goals
        self.reviewedAt = reviewedAt
        self.planSkipped = planSkipped
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        month = c.loose(String.self, "month").flatMap { MonthKey(String($0.prefix(7))) }
        goals = (c.loose([LossyElement<MonthGoal>].self, "goals") ?? []).compactMap(\.value)
        reviewedAt = c.loose(String.self, "reviewedAt")
        planSkipped = c.loose(Bool.self, "planSkipped") ?? false
    }
}

/// `GET /month-goals?months=` lu en entier : `{ months: [...] }` ou une liste nue.
public struct MonthGoalDocumentList: Decodable, Equatable, Sendable {
    public var months: [MonthGoalDocument]

    public init(months: [MonthGoalDocument]) {
        self.months = months
    }

    public init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode([LossyElement<MonthGoalDocument>].self) {
            months = list.compactMap(\.value)
            return
        }
        let c = try decoder.container(keyedBy: LooseKey.self)
        months = (c.loose([LossyElement<MonthGoalDocument>].self, "months", "items") ?? []).compactMap(\.value)
    }

    public func document(for month: MonthKey) -> MonthGoalDocument? {
        months.first { $0.month == month }
    }
}

public extension Endpoints {
    /// Enregistre la liste complète des objectifs d'un mois (tous champs gardés). Réponse : `{ ok, month }`.
    /// Lecture : `Endpoints.monthGoals(_:)` décodé en `MonthGoalDocumentList`.
    static func saveMonthGoalDocument(_ goals: [MonthGoal], for month: MonthKey) throws -> APIRequest {
        struct Body: Encodable { let goals: [MonthGoal] }
        return try .write(.patch, "/month-goals/\(month.rawValue)", json: Body(goals: goals))
    }
}
