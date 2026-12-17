import Foundation

public extension Endpoints {
    /// Mes réglages et objectifs.
    static func settings() -> APIRequest { .get("/settings") }

    /// Modifie mes réglages (seuls les champs envoyés changent ; `goalPlan` fusionné clé par clé).
    static func updateSettings(_ patch: SettingsPatch) throws -> APIRequest {
        try .write(.patch, "/settings", json: patch)
    }

    /// Les objectifs en vigueur à chaque date, du plus ancien au plus récent.
    static func goalHistory() -> APIRequest { .get("/goal-history") }

    /// L'objectif d'hydratation (litres).
    static func hydrationGoal() -> APIRequest { .get("/hydration-goal") }

    /// Modifie l'objectif d'hydratation (0 à 20 L, contrôlé par le serveur).
    static func setHydrationGoal(liters: Double) throws -> APIRequest {
        struct Body: Encodable { let goal: Double }
        return try .write(.patch, "/hydration-goal", json: Body(goal: liters))
    }

    /// Calcule le plan pour un brouillon partiel, sans rien enregistrer. `GoalPlanDraft()` rend le plan actuel.
    static func goalPlanPreview(_ draft: GoalPlanDraft) throws -> APIRequest {
        try .write(.post, "/goal-plan/preview", json: draft)
    }

    /// Calcule et enregistre le plan (profil et réglages ensemble). Sûre à rejouer. Réponse : `GoalPlanSaveResult`.
    static func saveGoalPlan(_ draft: GoalPlanDraft) throws -> APIRequest {
        try .write(.post, "/goal-plan", json: draft)
    }

    /// Fait suivre le plan après une pesée ou un changement de profil. Réponse : `GoalPlanRefreshResult`.
    /// `dryRun` : rend le patch sans l'écrire.
    static func refreshGoalPlan(dryRun: Bool = false) -> APIRequest {
        var request = APIRequest.write(.post, "/goal-plan/refresh")
        if dryRun { request.query["dryRun"] = "1" }
        return request
    }
}
