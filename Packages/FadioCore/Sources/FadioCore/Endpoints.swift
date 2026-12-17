import Foundation

/// Les routes du socle. Les écritures reçoivent une clé d'idempotence (la file la remplace par la sienne).
public enum Endpoints {
    public static func me() -> APIRequest { .get("/users/me") }

    public static func updateMe(_ patch: ProfilePatch) throws -> APIRequest {
        try .write(.patch, "/users/me", json: patch)
    }

    public static func onboardingStatus() -> APIRequest { .get("/onboarding/status") }

    public static func completeOnboarding(_ patch: ProfilePatch) throws -> APIRequest {
        try .write(.post, "/onboarding/complete", json: patch)
    }

    /// Calcule le plan sans rien enregistrer.
    public static func goalPlanPreview(_ draft: GoalPlanDraft) throws -> APIRequest {
        try .write(.post, "/goal-plan/preview", json: draft)
    }

    /// Calcule et enregistre le plan (profil et réglages ensemble). Sûre à rejouer.
    public static func saveGoalPlan(_ draft: GoalPlanDraft) throws -> APIRequest {
        try .write(.post, "/goal-plan", json: draft)
    }

    /// Fait suivre le plan après une pesée ou un changement de profil.
    public static func refreshGoalPlan() -> APIRequest { .write(.post, "/goal-plan/refresh") }

    /// La journée calculée ; `nil` = « aujourd'hui » résolu par le serveur dans le fuseau du profil.
    public static func day(_ key: DayKey? = nil) -> APIRequest {
        .get("/days/\(key?.rawValue ?? "today")")
    }

    /// Ajout rapide d'eau (additif : la clé d'idempotence évite de compter deux fois au rejeu).
    public static func logWater(liters: Double, on day: DayKey) throws -> APIRequest {
        struct Body: Encodable {
            let date: DayKey
            let type = "hydration"
            let water: Double
        }
        return try .write(.post, "/quick-entry/log", json: Body(date: day, water: liters))
    }

    /// Supprime définitivement le compte du porteur du jeton.
    public static func deleteAccount() -> APIRequest { .write(.delete, "/account") }
}
