import Foundation

// Réponses de démo du lot Surfaces (refonte). Ce fichier appartient à ce lot seul.

extension DemoData {
    /// Identifiant de la séance de démo partagée en image (capture : `YouSheetRoute.shareWorkout(sessionId:)`).
    static let shareDemoSessionID = "share-demo"

    func surfacesResponses() -> [(String, String)] {
        [
            // Une séance terminée et détaillée, pour l'écran de partage (image et fil). Clé propre à ce lot :
            // elle ne remplace aucune réponse commune.
            ("GET /workouts/sessions/\(Self.shareDemoSessionID)", Self.json(["session": shareDemoSession])),
        ]
    }

    private var shareDemoSession: [String: Any] {
        let day = today.adding(days: -1).rawValue
        func row(_ id: String, _ index: Int, _ reps: Int, _ kg: Double, warmup: Bool = false) -> [String: Any] {
            ["id": id, "setIndex": index, "reps": reps, "weightKg": kg, "completed": true,
             "setType": warmup ? "warmup" : "normal"]
        }
        return [
            "id": Self.shareDemoSessionID, "name": "Push", "entryDate": day, "status": "completed",
            "startedAt": "\(day)T17:30:00.000Z", "finishedAt": "\(day)T18:22:00.000Z", "durationSec": 3_120,
            "exerciseCount": 3, "energy": ["activeCalories": 412],
            "exercises": [
                ["id": "sd-e1", "name": "Développé couché", "orderIndex": 0, "sets": [
                    row("sd-1", 0, 12, 40, warmup: true), row("sd-2", 1, 8, 70), row("sd-3", 2, 8, 72.5), row("sd-4", 3, 6, 75),
                ]],
                ["id": "sd-e2", "name": "Développé incliné haltères", "orderIndex": 1, "sets": [
                    row("sd-5", 0, 10, 26), row("sd-6", 1, 10, 26), row("sd-7", 2, 10, 28),
                ]],
                ["id": "sd-e3", "name": "Dips", "orderIndex": 2, "sets": [
                    row("sd-8", 0, 12, 0), row("sd-9", 1, 10, 0),
                ]],
            ] as [[String: Any]],
        ]
    }
}
