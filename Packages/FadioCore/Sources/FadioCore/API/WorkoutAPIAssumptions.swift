import Foundation

/// Où lire l'identifiant d'un objet créé, dans la réponse de sa route de création
/// (pointeurs JSON pour `PendingWrite.Produces`).
///
/// Documentés : `/session/id` (`POST /workouts/sessions` → `{ session }`) et `/routine/id`
/// (`POST /workouts/routines` → `{ routine }`).
/// Les créations imbriquées renvoient le parent entier. OfflineQueue.createdID résout la ligne par indice.
public enum WorkoutResponsePointers {
    public static let session = "/session/id"
    public static let routine = "/routine/id"
    public static let routineDay = "/day/id"
    public static let routineExercise = "/exercise/id"
    public static let sessionExercise = "/exercise/id"
    public static let set = "/set/id"
    public static let customExercise = "/exercise/id"
    public static let committedSession = "/session/id"
}
