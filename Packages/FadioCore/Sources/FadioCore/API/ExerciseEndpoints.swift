import Foundation

/// Filtres du catalogue d'exercices.
public struct ExerciseQuery: Equatable, Sendable {
    public enum Scope: String, Sendable { case all, custom }

    public var text: String?
    public var category: ExerciseCategory?
    public var scope: Scope?
    public var includeArchived: Bool
    public var limit: Int?

    public init(text: String? = nil, category: ExerciseCategory? = nil, scope: Scope? = nil, includeArchived: Bool = false, limit: Int? = nil) {
        self.text = text
        self.category = category
        self.scope = scope
        self.includeArchived = includeArchived
        self.limit = limit
    }

    var items: [String: String] {
        var query: [String: String] = [:]
        query.workoutSet("q", text?.trimmingCharacters(in: .whitespacesAndNewlines))
        query.workoutSet("category", category?.rawValue)
        query.workoutSet("scope", scope?.rawValue)
        if includeArchived { query["includeArchived"] = "1" }
        query.workoutSet("limit", limit.map(String.init))
        return query
    }
}

public extension Endpoints {
    /// Le catalogue (commun + perso). Avec `etag`, le serveur répond 304 sans corps si rien n'a changé.
    static func exercises(_ query: ExerciseQuery = ExerciseQuery(), etag: String? = nil) -> APIRequest {
        .get("/workouts/exercises", query: query.items, headers: etag.map { ["If-None-Match": $0] } ?? [:])
    }

    /// Crée un exercice perso. Réponse : `{ exercise }` (voir `WorkoutResponsePointers.customExercise`).
    static func createExercise(_ input: ExerciseInput) throws -> APIRequest {
        try .write(.post, "/workouts/exercises", json: input)
    }

    static func updateExercise(_ exerciseId: String, _ input: ExerciseInput) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "exercises", exerciseId), json: input)
    }

    /// Archive un exercice perso (l'historique est gardé).
    static func archiveExercise(_ exerciseId: String) -> APIRequest {
        .write(.delete, workoutPath("workouts", "exercises", exerciseId))
    }

    static func restoreExercise(_ exerciseId: String) -> APIRequest {
        .write(.post, workoutPath("workouts", "exercises", exerciseId, "restore"))
    }

    /// Aperçu : ce que toucherait le remplacement d'un exercice perso par un exercice du catalogue.
    static func adoptExercisePreview(_ exerciseId: String) -> APIRequest {
        .get(workoutPath("workouts", "exercises", exerciseId, "adopt"))
    }

    /// Remplace un exercice perso par un exercice du catalogue partout (séances, programmes).
    ///
    /// HYPOTHÈSE : la doc ne donne pas le corps. On envoie `{ "targetExerciseId": … }`
    /// (nom de champ centralisé dans `WorkoutAPIAssumptions.adoptTargetField`).
    static func adoptExercise(_ exerciseId: String, catalogExerciseId: String) throws -> APIRequest {
        try .write(.post, workoutPath("workouts", "exercises", exerciseId, "adopt"),
                   json: [WorkoutAPIAssumptions.adoptTargetField: catalogExerciseId])
    }

    /// Mes unités par exercice.
    static func exerciseUnits() -> APIRequest { .get("/workouts/exercise-units") }

    static func setExerciseUnit(_ exerciseId: String, unit: ExerciseUnit) throws -> APIRequest {
        try .write(.put, workoutPath("workouts", "exercise-units", exerciseId), json: ["unit": unit.rawValue])
    }

    /// Renomme un exercice pour moi seul.
    static func setExerciseLabel(_ exerciseId: String, label: String) throws -> APIRequest {
        try .write(.put, workoutPath("workouts", "exercise-labels", exerciseId), json: ["label": label])
    }

    /// Unités et étiquettes ensemble.
    static func exercisePreferences() -> APIRequest { .get("/workouts/exercise-preferences") }
}
