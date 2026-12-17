import Foundation

public extension Endpoints {
    // MARK: Journée calculée

    /// La journée calculée ; `nil` = « aujourd'hui » résolu par le serveur dans le fuseau du profil.
    static func day(_ key: DayKey? = nil) -> APIRequest {
        .get("/days/\(key?.rawValue ?? "today")")
    }

    // MARK: Entrées

    /// Mes journées, de la plus ancienne à la plus récente (bornes incluses). Réponse : `LenientList<DayEntry>`.
    static func entries(from: DayKey? = nil, to: DayKey? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query["from"] = from?.rawValue
        query["to"] = to?.rawValue
        return .get("/entries", query: query)
    }

    /// Crée ou remplace la journée de `fields.date`. Réponse : `DayEntry`.
    static func upsertEntry(_ fields: EntryFields) throws -> APIRequest {
        try .write(.post, "/entries", json: fields)
    }

    /// Modifie une journée (créée si besoin quand elle est désignée par sa date). 409 si `clientUpdatedAt`
    /// est plus ancien que la version du serveur, sauf avec `force`.
    static func updateEntry(_ reference: EntryReference, _ fields: EntryFields) throws -> APIRequest {
        try .write(.patch, "/entries/\(reference.pathComponent)", json: fields)
    }

    /// Supprime une journée.
    static func deleteEntry(_ reference: EntryReference) -> APIRequest {
        .write(.delete, "/entries/\(reference.pathComponent)")
    }

    // MARK: Ajout rapide

    /// Ajout rapide (additif pour eau, repas, pas, séance). La clé d'idempotence évite de compter deux fois au rejeu.
    /// Réponse : `QuickLogResult`.
    static func quickLog(_ log: QuickLog) throws -> APIRequest {
        try .write(.post, "/quick-entry/log", json: log)
    }

    /// Ajout rapide d'eau.
    static func logWater(liters: Double, on day: DayKey) throws -> APIRequest {
        try quickLog(.hydration(water: liters, on: day))
    }

    /// Mes modèles d'ajout rapide, filtrés par type si besoin. Réponse : `LenientList<QuickTemplate>`.
    static func quickTemplates(type: QuickLogType? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query["type"] = type?.rawValue
        return .get("/quick-entry/templates", query: query)
    }

    static func createQuickTemplate(_ draft: QuickTemplateDraft) throws -> APIRequest {
        try .write(.post, "/quick-entry/templates", json: draft)
    }

    static func updateQuickTemplate(id: FlexibleID, _ patch: QuickTemplatePatch) throws -> APIRequest {
        try .write(.patch, "/quick-entry/templates/\(LenientPath.component(id.rawValue))", json: patch)
    }

    static func deleteQuickTemplate(id: FlexibleID) -> APIRequest {
        .write(.delete, "/quick-entry/templates/\(LenientPath.component(id.rawValue))")
    }

    // MARK: Activités

    /// Mes activités récurrentes. Réponse : `LenientList<Activity>`.
    static func activities() -> APIRequest { .get("/activities") }

    static func createActivity(_ draft: ActivityDraft) throws -> APIRequest {
        try .write(.post, "/activities", json: draft)
    }

    /// Remplace toute la liste d'activités.
    static func replaceActivities(_ activities: [ActivityDraft]) throws -> APIRequest {
        struct Body: Encodable { let activities: [ActivityDraft] }
        return try .write(.put, "/activities", json: Body(activities: activities))
    }

    static func updateActivity(key: String, _ patch: ActivityPatch) throws -> APIRequest {
        try .write(.patch, "/activities/\(LenientPath.component(key))", json: patch)
    }

    static func deleteActivity(key: String) -> APIRequest {
        .write(.delete, "/activities/\(LenientPath.component(key))")
    }

    // MARK: Mois

    /// Le focus d'un mois. Réponse : `MonthFocus`.
    static func monthFocus(_ month: MonthKey) -> APIRequest {
        .get("/month-focus", query: ["month": month.rawValue])
    }

    /// Enregistre le focus d'un mois.
    static func setMonthFocus(_ focus: String, for month: MonthKey) throws -> APIRequest {
        struct Body: Encodable { let month: MonthKey; let focus: String }
        return try .write(.put, "/month-focus", json: Body(month: month, focus: focus))
    }

    /// Modifie le focus d'un mois donné.
    static func updateMonthFocus(_ focus: String, for month: MonthKey) throws -> APIRequest {
        struct Body: Encodable { let focus: String }
        return try .write(.patch, "/month-focus/\(month.rawValue)", json: Body(focus: focus))
    }

    /// Les objectifs de plusieurs mois. Réponse : `MonthGoalsList`.
    static func monthGoals(_ months: [MonthKey]) -> APIRequest {
        .get("/month-goals", query: ["months": months.map(\.rawValue).joined(separator: ",")])
    }

    /// Enregistre les objectifs d'un mois. Hypothèse : corps `{ goals: [...] }`. Réponse : `MonthGoalsSaveResult`.
    static func setMonthGoals(_ goals: [MonthGoalItem], for month: MonthKey) throws -> APIRequest {
        struct Body: Encodable { let goals: [MonthGoalItem] }
        return try .write(.patch, "/month-goals/\(month.rawValue)", json: Body(goals: goals))
    }
}
