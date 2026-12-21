import Foundation

// Réponses de démo du lot Social (refonte). Ce fichier appartient à ce lot seul.
// Formes du serveur FitTrack : posts `postType: workout` avec `payload` (exercices, records, rang),
// classement `{ entries: [...] }` avec XP, niveau et série. Les identifiants p1, p2, p3 et le nombre
// d'éléments du fil (3) sont gardés : les tests de démo et les commentaires s'y fient.

extension DemoData {
    func socialResponses() -> [(String, String)] {
        [
            ("GET /social/feed", socialFeedJSON),
            ("GET /social/posts/p1/workout", socialSharedWorkoutJSON),
            ("GET /gamification/leaderboard", socialLeaderboardJSON),
        ]
    }

    private func socialStamp(_ day: DayKey, _ time: String) -> String { "\(day.rawValue)T\(time):00.000Z" }

    private var socialFeedJSON: String {
        let yesterday = today.adding(days: -1)
        let posts: [[String: Any]] = [
            ["id": "p1", "actor": Self.friends[0], "content": "Premier 95 kg au squat 🎉", "visibility": "friends",
             "postType": "workout", "mediaUrls": [], "commentsCount": 3, "createdAt": socialStamp(today, "07:10"),
             "reactions": ["total": 6, "byType": ["fire": 4, "strong": 2], "mine": ["fire"]],
             "payload": [
                "id": "lea-s1", "name": "Jambes", "entryDate": today.rawValue,
                "startedAt": socialStamp(today, "06:05"), "completedAt": socialStamp(today, "07:03"),
                "durationMin": 58, "volumeKg": 6_240, "calories": 430, "sets": 21, "exerciseCount": 6,
                "sessionNumber": 120, "milestone": 120,
                "exercises": [
                    ["name": "Squat", "setCount": 5, "topWeightKg": 95, "topReps": 5],
                    ["name": "Presse à cuisses", "setCount": 4, "topWeightKg": 180, "topReps": 10],
                    ["name": "Fentes marchées", "setCount": 3, "topWeightKg": 20, "topReps": 12],
                    ["name": "Leg curl", "setCount": 3, "topWeightKg": 40, "topReps": 12],
                    ["name": "Mollets debout", "setCount": 4, "topWeightKg": 60, "topReps": 15],
                ],
                "personalRecords": [
                    ["exerciseName": "Squat", "prType": "max_weight_kg", "value": 95, "unit": "kg"],
                ],
             ] as [String: Any]],
            // La course : distance, allure et tracé ne sont pas encore servis par l'API (besoin backend).
            // La démo les montre pour la capture de la carte course, qui ne s'affiche que s'ils existent.
            ["id": "p2", "actor": Self.friends[1], "content": "10 km ce matin, sous la pluie mais content.", "visibility": "friends",
             "postType": "workout", "mediaUrls": [], "commentsCount": 1, "createdAt": socialStamp(yesterday, "19:45"),
             "reactions": ["total": 3, "byType": ["like": 3], "mine": []],
             "payload": [
                "id": "hugo-run", "name": "Course du matin", "entryDate": yesterday.rawValue,
                "durationMin": 52, "calories": 640, "distanceKm": 10.02,
                "route": socialRoute,
             ] as [String: Any]],
            ["id": "p3", "actor": Self.friends[2], "content": "Semaine complète : 4 séances sur 4 ✅", "visibility": "friends",
             "postType": "text", "mediaUrls": [], "commentsCount": 0, "createdAt": socialStamp(yesterday, "12:30"),
             "reactions": ["total": 6, "byType": ["strong": 5, "fire": 1], "mine": ["strong"]], "payload": [:] as [String: Any]],
        ]
        return Self.json(["items": posts.map { post -> [String: Any] in
            ["id": "post:\(post["id"] ?? "")", "type": "post", "createdAt": post["createdAt"] ?? "", "actor": post["actor"] ?? [:],
             "post": post, "payload": [:] as [String: Any], "visibility": "friends"]
        }])
    }

    /// Une boucle au bord de l'eau, à Paris.
    private var socialRoute: [[Double]] {
        let base = (lat: 48.8460, lng: 2.3700)
        let shape: [(Double, Double)] = [(0, 0), (0.004, 0.006), (0.009, 0.010), (0.013, 0.018), (0.012, 0.026),
                                         (0.007, 0.030), (0.002, 0.025), (-0.002, 0.016), (-0.003, 0.008), (0, 0)]
        return shape.map { [base.lat + $0.0, base.lng + $0.1] }
    }

    private var socialSharedWorkoutJSON: String {
        // Construit par morceaux typés : un seul littéral imbriqué dépasse le temps de vérification des types.
        func set(_ reps: Int, _ kg: Double) -> [String: Any] { ["reps": reps, "weightKg": kg] }
        var squat: [[String: Any]] = [["reps": 8, "weightKg": 60.0, "setType": "warmup"]]
        squat += [set(5, 90), set(5, 92.5), set(5, 95), set(5, 95)]
        let press: [[String: Any]] = [set(10, 160), set(10, 170), set(10, 180), set(10, 180)]
        let lunges: [[String: Any]] = [set(12, 20), set(12, 20), set(12, 20)]
        let curl: [[String: Any]] = [set(12, 40), set(12, 40), set(10, 40)]
        let calves: [[String: Any]] = [set(15, 60), set(15, 60), set(15, 60), set(12, 60)]
        let plank: [[String: Any]] = [["durationSec": 60], ["durationSec": 60]]
        let exercises: [[String: Any]] = [
            ["name": "Squat", "sets": squat],
            ["name": "Presse à cuisses", "sets": press],
            ["name": "Fentes marchées", "sets": lunges],
            ["name": "Leg curl", "sets": curl],
            ["name": "Mollets debout", "sets": calves],
            ["name": "Gainage", "sets": plank],
        ]
        var session: [String: Any] = ["id": "lea-s1", "name": "Jambes", "entryDate": today.rawValue, "durationSec": 3_480]
        session["exercises"] = exercises
        return Self.json(["postId": "p1", "session": session])
    }

    /// Quatre lignes (les tests de démo comptent quatre personnes), avec les deux formes : `value` et XP / niveau / série.
    private var socialLeaderboardJSON: String {
        let entries: [[String: Any]] = [
            ["rank": 1, "userId": "u-lea", "username": "lea", "displayName": "Léa", "avatarUrl": Self.leaAvatar,
             "xp": 1_840, "level": 8, "streak": 5, "value": 5, "isSelf": false, "isMe": false],
            ["rank": 2, "userId": Self.userID, "username": "camille", "displayName": "Camille", "xp": 1_450, "level": 7, "streak": 12,
             "value": 4, "isSelf": true, "isMe": true],
            ["rank": 3, "userId": "u-hugo", "username": "hugo", "displayName": "Hugo", "avatarUrl": Self.hugoAvatar,
             "xp": 1_410, "level": 7, "streak": 0, "value": 3, "isSelf": false],
            ["rank": 4, "userId": "u-ines", "username": "ines", "displayName": "Inès", "xp": 980, "level": 5, "streak": 3,
             "value": 2, "isSelf": false],
        ]
        return Self.json(["entries": entries])
    }
}
