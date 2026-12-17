import Foundation

public extension Endpoints {
    /// Progression d'un exercice (meilleure série, 1RM estimé par séance). `limit` : nombre de séances.
    static func exerciseProgression(_ exerciseId: String, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query.workoutSet("limit", limit.map(String.init))
        return .get(workoutPath("workouts", "progression", "exercises", exerciseId), query: query)
    }

    /// Mes records personnels, d'un exercice ou de tous.
    static func personalRecords(exerciseId: String? = nil, limit: Int? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query.workoutSet("exerciseId", exerciseId)
        query.workoutSet("limit", limit.map(String.init))
        return .get("/workouts/prs", query: query)
    }

    /// Charge d'entraînement par groupe musculaire, du jour `from` au jour `to` inclus.
    static func loadSummary(from: DayKey? = nil, to: DayKey? = nil) -> APIRequest {
        var query: [String: String] = [:]
        query.workoutSet("from", from?.rawValue)
        query.workoutSet("to", to?.rawValue)
        return .get("/workouts/load-summary", query: query)
    }
}
