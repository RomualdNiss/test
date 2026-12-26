import Foundation

public extension Endpoints {
    /// Mon profil.
    static func me() -> APIRequest { .get("/users/me") }

    /// Modifie mon profil (seuls les champs envoyés changent).
    static func updateMe(_ patch: ProfilePatch) throws -> APIRequest {
        try .write(.patch, "/users/me", json: patch)
    }

    /// Ce pseudo est-il libre ? Réponse : `UsernameAvailability`.
    static func usernameAvailability(_ username: String) -> APIRequest {
        .get("/users/username-availability", query: ["username": username])
    }

    /// Mes données privées (notes médicales, clé OpenAI). En ligne seulement.
    static func privateData() -> APIRequest { .get("/users/me/private") }

    /// Modifie mes données privées. Limité à 20 par minute.
    static func updatePrivateData(_ patch: PrivateDataPatch) throws -> APIRequest {
        try .write(.patch, "/users/me/private", json: patch)
    }

    /// Le profil public d'un autre utilisateur (selon sa visibilité et notre lien).
    static func publicProfile(userId: String) -> APIRequest {
        .get("/users/\(LenientPath.component(userId))/public-profile")
    }

    /// Où en est la configuration du compte.
    static func onboardingStatus() -> APIRequest { .get("/onboarding/status") }

    /// Termine l'inscription, avec un patch de profil facultatif.
    static func completeOnboarding(_ patch: ProfilePatch) throws -> APIRequest {
        try .write(.post, "/onboarding/complete", json: patch)
    }

    /// Marque le tutoriel comme vu (ou non).
    static func setTutorialCompleted(_ completed: Bool) throws -> APIRequest {
        struct Body: Encodable { let completed: Bool }
        return try .write(.post, "/onboarding/tutorial", json: Body(completed: completed))
    }
}
