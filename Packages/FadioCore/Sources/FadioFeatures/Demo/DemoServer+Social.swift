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
            ("GET /gamification/leaderboard", leaderboardJSON(metric: "xp", days: 7)),
            ("GET /social/challenges", challengesJSON),
        ]
    }

    /// Un défi du mois avec trois amis, et une invitation de Hugo pour la semaine.
    private var challengesJSON: String {
        let instant = now
        let context = FadioContext.stub(now: { instant }, timeZone: timeZone)
        let month = ChallengeRules.range(.month, containing: today, context: context)
        let week = ChallengeRules.range(.week, containing: today, context: context)
        let me: [String: Any] = ["id": Self.userID, "username": "camille", "displayName": "Camille"]
        func member(_ user: [String: Any], _ value: Int?, joined: Bool = true, isMe: Bool = false) -> [String: Any] {
            var object: [String: Any] = ["user": user, "isMe": isMe, "status": joined ? "joined" : "invited"]
            if let value { object["value"] = value }
            return object
        }
        let done = sessions.filter { $0.status == "completed" && $0.day >= month.start && $0.day <= today }.count
        let mine: [String: Any] = [
            "id": "c0000000-0000-4000-8000-000000000001", "metric": "workouts", "period": "month", "target": 12,
            "start": month.start.rawValue, "end": month.end.rawValue, "ownerId": Self.userID, "isOwner": true, "myStatus": "joined",
            "participants": [member(me, done, isMe: true), member(Self.friends[0], 9), member(Self.friends[1], 6),
                             member(Self.friends[2], nil, joined: false)],
        ]
        let invitation: [String: Any] = [
            "id": "c0000000-0000-4000-8000-000000000002", "metric": "minutes", "period": "week", "target": 150,
            "start": week.start.rawValue, "end": week.end.rawValue, "ownerId": "u-hugo", "isOwner": false, "myStatus": "invited",
            "participants": [member(Self.friends[1], nil), member(me, nil, joined: false, isMe: true)],
        ]
        let list: [[String: Any]] = [mine, invitation]
        return Self.json(["configured": true, "challenges": list])
    }

    private func socialStamp(_ day: DayKey, _ time: String) -> String { "\(day.rawValue)T\(time):00.000Z" }

    private var socialFeedJSON: String {
        Self.json(["items": socialPosts.map { post -> [String: Any] in
            ["id": "post:\(post["id"] ?? "")", "type": "post", "createdAt": post["createdAt"] ?? "", "actor": post["actor"] ?? [:],
             "post": post, "payload": [:] as [String: Any], "visibility": "friends"]
        }])
    }

    /// Les publications du fil, aussi montrées sur le profil de leur auteur.
    var socialPosts: [[String: Any]] {
        let yesterday = today.adding(days: -1)
        return [
            ["id": "p1", "actor": Self.friends[0], "content": "Premier 95 kg au squat 🎉", "visibility": "friends",
             "postType": "workout", "mediaUrls": [], "commentsCount": 3, "createdAt": socialStamp(today, "07:10"),
             "reactions": ["total": 6, "byType": ["fire": 4, "strong": 2], "mine": ["fire"], "types": ["like", "fire", "strong", "fast"]],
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
             "reactions": ["total": 3, "byType": ["fast": 2, "like": 1], "mine": [], "types": ["like", "fire", "strong", "fast"]],
             "payload": [
                "id": "hugo-run", "name": "Course du matin", "entryDate": yesterday.rawValue,
                "durationMin": 52, "calories": 640, "distanceKm": 10.02,
                "route": socialRoute,
             ] as [String: Any]],
            ["id": "p3", "actor": Self.friends[2], "content": "Semaine complète : 4 séances sur 4 ✅", "visibility": "friends",
             "postType": "text", "mediaUrls": [], "commentsCount": 0, "createdAt": socialStamp(yesterday, "12:30"),
             "reactions": ["total": 6, "byType": ["strong": 5, "fire": 1], "mine": ["strong"], "types": ["like", "fire", "strong", "fast"]], "payload": [:] as [String: Any]],
        ]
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
            ["name": "Fentes marchées", "sets": lunges, "supersetGroup": "A", "restSecDefault": 90],
            ["name": "Leg curl", "sets": curl, "supersetGroup": "A", "restSecDefault": 90],
            ["name": "Mollets debout", "sets": calves],
            ["name": "Gainage", "sets": plank],
        ]
        var session: [String: Any] = ["id": "lea-s1", "name": "Jambes", "entryDate": today.rawValue, "durationSec": 3_480]
        session["exercises"] = exercises
        return Self.json(["postId": "p1", "session": session])
    }

    /// Quatre lignes (les tests de démo comptent quatre personnes), avec la valeur de la mesure demandée.
    func leaderboardJSON(metric: String, days: Int) -> String {
        struct Line { let id: String, name: String, xp: Int, level: Int, streak: Int, week: [String: Int], month: [String: Int], avatar: String? }
        let lines = [
            Line(id: "u-lea", name: "Léa", xp: 1_840, level: 8, streak: 5, week: ["sessions": 4, "steps": 61_200, "volume": 21_400],
                 month: ["sessions": 15, "steps": 248_000, "volume": 84_600], avatar: Self.leaAvatar),
            Line(id: Self.userID, name: "Camille", xp: 1_450, level: 7, streak: 12, week: ["sessions": 3, "steps": 58_900, "volume": 9_800],
                 month: ["sessions": 12, "steps": 232_400, "volume": 41_300], avatar: nil),
            Line(id: "u-hugo", name: "Hugo", xp: 1_410, level: 7, streak: 0, week: ["sessions": 5, "steps": 43_700, "volume": 28_900],
                 month: ["sessions": 17, "steps": 187_300, "volume": 112_500], avatar: Self.hugoAvatar),
            Line(id: "u-ines", name: "Inès", xp: 980, level: 5, streak: 3, week: ["sessions": 2, "steps": 70_100, "volume": 5_200],
                 month: ["sessions": 9, "steps": 281_600, "volume": 20_700], avatar: nil),
        ]
        func value(_ line: Line) -> Int {
            switch metric {
            case "streak": return line.streak
            case "level": return line.level
            case "sessions", "steps", "volume": return (days > 7 ? line.month : line.week)[metric] ?? 0
            default: return line.xp
            }
        }
        let sorted = lines.sorted { value($0) > value($1) }
        var entries: [[String: Any]] = []
        for (index, line) in sorted.enumerated() {
            var entry: [String: Any] = ["rank": index + 1, "userId": line.id, "username": line.id.replacingOccurrences(of: "u-", with: ""),
                                        "displayName": line.name, "xp": line.xp, "level": line.level, "streak": line.streak]
            entry["value"] = value(line)
            entry["isSelf"] = line.id == Self.userID
            if let avatar = line.avatar { entry["avatarUrl"] = avatar }
            entries.append(entry)
        }
        return Self.json(["entries": entries, "metric": metric, "days": days])
    }
}
