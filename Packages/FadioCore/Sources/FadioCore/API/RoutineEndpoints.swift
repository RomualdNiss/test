import Foundation

public extension Endpoints {
    /// Mes programmes (`archived: true` : les archivés).
    static func routines(archived: Bool = false, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        if archived { query["archived"] = "1" }
        query.workoutSet("limit", limit.map(String.init))
        return .get("/workouts/routines", query: query)
    }

    /// Réponse : `{ routine }` (voir `WorkoutResponsePointers.routine`).
    static func createRoutine(_ input: RoutineInput) throws -> APIRequest {
        try .write(.post, "/workouts/routines", json: input)
    }

    static func routine(_ routineId: String) -> APIRequest {
        .get(workoutPath("workouts", "routines", routineId))
    }

    static func updateRoutine(_ routineId: String, _ input: RoutineInput) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "routines", routineId), json: input)
    }

    /// Supprime un programme, ses jours et leurs exercices.
    static func deleteRoutine(_ routineId: String) -> APIRequest {
        .write(.delete, workoutPath("workouts", "routines", routineId))
    }

    static func addRoutineDay(routineId: String, _ input: RoutineDayInput) throws -> APIRequest {
        try .write(.post, workoutPath("workouts", "routines", routineId, "days"), json: input)
    }

    static func updateRoutineDay(_ dayId: String, _ input: RoutineDayInput) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "routines", "days", dayId), json: input)
    }

    static func deleteRoutineDay(_ dayId: String) -> APIRequest {
        .write(.delete, workoutPath("workouts", "routines", "days", dayId))
    }

    static func addRoutineExercise(dayId: String, _ input: RoutineExerciseInput) throws -> APIRequest {
        try .write(.post, workoutPath("workouts", "routines", "days", dayId, "exercises"), json: input)
    }

    /// Cibles, ordre, repos d'un exercice du programme.
    static func updateRoutineExercise(_ routineExerciseId: String, _ input: RoutineExerciseInput) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "routines", "exercises", routineExerciseId), json: input)
    }

    static func deleteRoutineExercise(_ routineExerciseId: String) -> APIRequest {
        .write(.delete, workoutPath("workouts", "routines", "exercises", routineExerciseId))
    }

    /// Crée les séances prévues d'un programme sur des semaines.
    static func scheduleRoutine(_ input: RoutineScheduleInput) throws -> APIRequest {
        try .write(.post, "/workouts/schedule", json: input)
    }
}
