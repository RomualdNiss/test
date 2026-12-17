import Foundation

/// Où lire l'identifiant d'un objet créé, dans la réponse de sa route de création
/// (pointeurs JSON pour `PendingWrite.Produces`).
///
/// Documentés : `/session/id` (`POST /workouts/sessions` → `{ session }`) et `/routine/id`
/// (`POST /workouts/routines` → `{ routine }`).
/// HYPOTHÈSES (formes de réponse non documentées) : regroupées ici pour les changer en un seul endroit.
public enum WorkoutResponsePointers {
    public static let session = "/session/id"
    public static let routine = "/routine/id"
    /// HYPOTHÈSE : `POST /workouts/routines/:id/days` → `{ day: { id } }`.
    public static let routineDay = "/day/id"
    /// HYPOTHÈSE : `POST /workouts/routines/days/:dayId/exercises` → `{ exercise: { id } }`.
    public static let routineExercise = "/exercise/id"
    /// HYPOTHÈSE : `POST /workouts/sessions/:id/exercises` → `{ exercise: { id } }`.
    public static let sessionExercise = "/exercise/id"
    /// HYPOTHÈSE : `POST /workouts/exercises/:sessionExerciseId/sets` → `{ set: { id } }`.
    public static let set = "/set/id"
    /// HYPOTHÈSE : `POST /workouts/exercises` → `{ exercise: { id } }`.
    public static let customExercise = "/exercise/id"
    /// HYPOTHÈSE : `POST /workouts/sessions/commit` → `{ session: { id } }`.
    public static let committedSession = "/session/id"
}

/// Autres hypothèses sur des corps non documentés.
public enum WorkoutAPIAssumptions {
    /// Champ du corps de `POST /workouts/exercises/:id/adopt` qui désigne l'exercice du catalogue.
    public static let adoptTargetField = "targetExerciseId"
}
