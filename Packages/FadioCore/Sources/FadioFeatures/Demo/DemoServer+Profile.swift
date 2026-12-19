import Foundation

// Réponses de démo du lot Profile (refonte). Ce fichier appartient à ce lot seul.

extension DemoData {
    func profileResponses() -> [(String, String)] {
        let current = MonthKey(today)
        let previous = DayMath.previous(current)
        return [
            // Objectifs du mois, forme complète (type, priorité, métrique). Le mois en cours garde les deux
            // objectifs de la réponse commune (mêmes titres) ; le mois passé en a un à reprendre.
            ("GET /month-goals", Self.json(["months": [
                ["month": previous.rawValue, "reviewedAt": NSNull(), "planSkipped": false, "goals": [
                    ["id": "nov-1", "title": "12 séances", "priority": "primary", "type": "auto", "metric": "sessions",
                     "target": 12, "direction": "atLeast"],
                    ["id": "nov-2", "title": "Reprendre la course", "priority": "secondary", "type": "check", "outcome": "missed"],
                ]],
                ["month": current.rawValue, "reviewedAt": NSNull(), "planSkipped": false, "goals": [
                    ["id": "dec-1", "title": "3 séances par semaine", "priority": "primary", "type": "auto", "metric": "sessions",
                     "target": 12, "direction": "atLeast"],
                    ["id": "dec-2", "title": "Préparer mes déjeuners", "priority": "secondary", "type": "check", "outcome": "achieved"],
                ]],
            ]])),
            ("GET /workouts/prs", Self.json(["records": [
                ["id": "pr-1", "exerciseId": "ex-squat", "exerciseName": "Squat", "type": "weight", "value": 77.5,
                 "weightKg": 77.5, "reps": 5, "achievedAt": "\(today.adding(days: -9).rawValue)T18:20:00.000Z"],
                ["id": "pr-2", "exerciseId": "ex-bench", "exerciseName": "Développé couché", "type": "weight", "value": 50,
                 "weightKg": 50, "reps": 6, "achievedAt": "\(today.adding(days: -16).rawValue)T18:10:00.000Z"],
                ["id": "pr-3", "exerciseId": "ex-row", "exerciseName": "Rowing barre", "type": "e1rm", "value": 52,
                 "estimatedOneRepMaxKg": 52, "achievedAt": "\(today.adding(days: -23).rawValue)T18:15:00.000Z"],
            ]])),
        ]
    }
}
