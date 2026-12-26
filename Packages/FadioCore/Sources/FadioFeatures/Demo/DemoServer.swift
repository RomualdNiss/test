import Foundation

/// Un faux serveur réaliste pour le mode démo de l'app (captures d'écran en CI, sans compte ni réseau).
///
/// Les réponses suivent les formes de la doc de l'API (les mêmes que dans les tests FadioCore). Les valeurs
/// que l'API calcule (restes, statuts, totaux) sont écrites telles qu'elle les rendrait, cohérentes entre elles.
/// Les écritures ne sont pas servies : l'app de démo écrit dans un `RecordingWriter`.
///
/// Deux formes :
/// - `sender(now:timeZone:)` : un `StubSender` (réponse par « MÉTHODE /chemin », sans la query). Les séances y sont
///   celles du jour seulement, pour que le fil d'Aujourd'hui reste juste.
/// - `context(now:timeZone:writer:)` : un contexte dont le serveur lit aussi la query (séances par date, période,
///   statut). C'est la forme à préférer : la Semaine et l'historique y sont complets.
public enum DemoServer {
    /// Un serveur rempli pour « aujourd'hui » = le jour de `now` dans `timeZone`.
    public static func sender(now: Date, timeZone: TimeZone) -> StubSender {
        let data = DemoData(now: now, timeZone: timeZone)
        let sender = StubSender()
        for (key, json) in data.responses() {
            sender.respond(key, json: json)
        }
        sender.respond("GET /workouts/sessions", json: data.sessionsJSON(data.sessions.filter { $0.day == data.today }))
        return sender
    }

    /// Le contexte de démo complet (séances filtrées selon la query, comme le ferait l'API).
    public static func context(now: Date, timeZone: TimeZone, writer: any WriteQueueing = RecordingWriter()) -> FadioContext {
        let sender = DemoSender(data: DemoData(now: now, timeZone: timeZone))
        return FadioContext(reader: CachingReader(sender: sender, cache: MemoryResponseCache(), now: { now }),
                            writer: writer, now: { now }, timeZone: { timeZone })
    }

    /// Le serveur de démo qui lit la query (à passer à un `CachingReader`).
    public static func querySender(now: Date, timeZone: TimeZone) -> any APISending {
        DemoSender(data: DemoData(now: now, timeZone: timeZone))
    }

    /// Le profil de démo (Camille, Europe/Paris, perte modérée).
    public static func profile() -> UserProfile {
        // Le JSON vient de nous : son décodage ne peut pas échouer (vérifié par les tests).
        try! JSONCoding.decoder.decode(UserProfile.self, from: Data(DemoData.profileJSON.utf8))
    }
}

/// Le serveur qui lit la query : séances par date / période / statut, le reste comme `sender(now:timeZone:)`.
final class DemoSender: APISending, @unchecked Sendable {
    private let data: DemoData
    private let base: StubSender

    init(data: DemoData) {
        self.data = data
        base = StubSender()
        for (key, json) in data.responses() {
            base.respond(key, json: json)
        }
    }

    func send(_ request: APIRequest) async throws -> HTTPResponse {
        if request.method == .get, request.path == "/workouts/sessions" {
            // Avec les exercices et les séries (liste « Mes exercices » du catalogue).
            if request.query["view"] == "full" {
                let json = data.fullSessionsJSON(data.sessions(matching: request.query))
                return HTTPResponse(status: 200, headers: [:], body: Data(json.utf8))
            }
            // « Mes stats » : une période entière, avec un historique plus long (`DemoServer+Recap.swift`).
            if let json = data.recapSessionsJSON(matching: request.query) {
                return HTTPResponse(status: 200, headers: [:], body: Data(json.utf8))
            }
            return HTTPResponse(status: 200, headers: [:], body: Data(data.sessionsJSON(data.sessions(matching: request.query)).utf8))
        }
        // Le classement dépend de la mesure et de la période demandées.
        if request.method == .get, request.path == "/gamification/leaderboard" {
            let json = data.leaderboardJSON(metric: request.query["metric"] ?? "xp", days: request.query["days"].flatMap(Int.init) ?? 7)
            return HTTPResponse(status: 200, headers: [:], body: Data(json.utf8))
        }
        if request.method == .get, let json = data.socialPeopleJSON(path: request.path, query: request.query) {
            return HTTPResponse(status: 200, headers: [:], body: Data(json.utf8))
        }
        // L'aperçu du plan suit le rythme demandé, comme le vrai serveur.
        if request.method == .post, request.path == "/goal-plan/preview" {
            return HTTPResponse(status: 200, headers: [:], body: Data(data.goalPlanPreviewJSON(request.body).utf8))
        }
        let response = try await base.send(request)
        if request.method == .get, request.path == "/entries",
           let json = data.recapEntriesJSON(matching: request.query, base: response.body) {
            return HTTPResponse(status: 200, headers: [:], body: Data(json.utf8))
        }
        return response
    }
}

/// Les données de démo, toutes relatives à « aujourd'hui ».
struct DemoData {
    struct Session {
        let id: String
        let name: String
        let day: DayKey
        let status: String
        let durationSec: Int?
        let routineDayId: String?
    }

    let now: Date
    let timeZone: TimeZone
    let today: DayKey
    let weekStart: DayKey
    let sessions: [Session]

    init(now: Date, timeZone: TimeZone) {
        self.now = now
        self.timeZone = timeZone
        let context = FadioContext(reader: CachingReader(sender: StubSender(), cache: MemoryResponseCache()),
                                   writer: RecordingWriter(), now: { now }, timeZone: { timeZone })
        today = context.today
        weekStart = context.weekStart(containing: context.today)

        var sessions: [Session] = []
        // Cette semaine : les jours passés (au plus 3) ont leur séance faite.
        let names = [("Push", "day-push"), ("Pull", "day-pull"), ("Jambes", "day-legs")]
        var day = weekStart
        var index = 0
        while day < today, index < 3 {
            let (name, dayID) = names[index]
            sessions.append(Session(id: "s-\(day.rawValue)", name: name, day: day, status: "completed",
                                    durationSec: 3_600 + index * 420, routineDayId: dayID))
            day = day.adding(days: 1)
            index += 1
        }
        // Les 8 semaines d'avant : lundi, mercredi, vendredi.
        for week in 1...8 {
            let start = weekStart.adding(days: -7 * week)
            for (offset, (name, dayID)) in zip([0, 2, 4], names) {
                let d = start.adding(days: offset)
                sessions.append(Session(id: "s-\(d.rawValue)", name: name, day: d, status: "completed",
                                        durationSec: 3_300 + offset * 300, routineDayId: dayID))
            }
        }
        // Aujourd'hui : la séance « Push » prévue.
        sessions.append(Session(id: "s-today", name: "Push", day: today, status: "planned", durationSec: nil, routineDayId: "day-push"))
        self.sessions = sessions.sorted { $0.day > $1.day }
    }

    // MARK: Séances

    func sessions(matching query: [String: String]) -> [Session] {
        var list = sessions
        if let date = query["date"].flatMap(DayKey.init) { list = list.filter { $0.day == date } }
        if let from = query["from"].flatMap(DayKey.init) { list = list.filter { $0.day >= from } }
        if let to = query["to"].flatMap(DayKey.init) { list = list.filter { $0.day <= to } }
        if let status = query["status"] { list = list.filter { $0.status == status } }
        if let limit = query["limit"].flatMap(Int.init) { list = Array(list.prefix(limit)) }
        return list
    }

    func sessionsJSON(_ list: [Session]) -> String {
        Self.json(["sessions": list.map(sessionObject), "hasMore": false, "nextCursor": NSNull()])
    }

    private func sessionObject(_ s: Session) -> [String: Any] {
        var object: [String: Any] = ["id": s.id, "name": s.name, "entryDate": s.day.rawValue, "status": s.status,
                                     "sourceRoutineId": "routine-ppl", "exerciseCount": 5]
        if let routineDayId = s.routineDayId { object["sourceRoutineDayId"] = routineDayId }
        if let duration = s.durationSec {
            object["durationSec"] = duration
            object["startedAt"] = "\(s.day.rawValue)T17:30:00.000Z"
            object["finishedAt"] = "\(s.day.rawValue)T18:30:00.000Z"
            object["energy"] = ["activeCalories": 380 + duration / 60]
        }
        object.merge(recapTotals(for: s)) { _, new in new }
        return object
    }

    // MARK: Réponses (une par « MÉTHODE /chemin »)

    func responses() -> [(String, String)] {
        baseResponses() + todayResponses() + workoutResponses() + nutritionResponses()
            + socialResponses() + profileResponses() + surfacesResponses()
    }

    /// Les réponses communes. Chaque domaine ajoute (ou remplace : la dernière gagne) les siennes
    /// dans `DemoServer+<Domaine>.swift`.
    private func baseResponses() -> [(String, String)] {
        [
            ("GET /users/me", Self.profileJSON),
            ("GET /users/me/private", Self.json(["medicalNotes": "", "openaiApiKey": "demo-cle-factice"])),
            ("GET /onboarding/status", Self.json(["completed": true])),
            // L'inscription en démo : tout pseudo est libre, le nom s'enregistre.
            ("GET /users/username-availability", Self.json(["available": true])),
            ("PATCH /users/me", Self.profileJSON),
            ("GET /days/\(today.rawValue)", dayJSON),
            ("GET /days/today", dayJSON),
            ("GET /entries", entriesJSON),
            ("GET /settings", Self.settingsJSON),
            ("GET /hydration-goal", Self.json(["goal": 2.5])),
            ("GET /goal-history", goalHistoryJSON),
            ("GET /nutrition/meals", mealsJSON),
            ("GET /nutrition/foods/history", Self.foodHistoryJSON),
            // Un produit scanné (ou son code tapé au clavier) : la fiche avec macros et quantité.
            ("GET /nutrition/foods/barcode/3017620422003", Self.json(["food": Self.skyrFood, "source": "openfoodfacts"])),
            ("GET /nutrition/recipes", Self.recipesJSON),
            ("GET /workouts/routines", Self.routinesJSON),
            ("GET /workouts/sessions/live", Self.json(["session": NSNull()])),
            ("GET /workouts/exercises", Self.exercisesJSON),
            ("GET /workouts/schedule", Self.json(["schedule": []])),
            ("GET /data-quality/issues", dataQualityJSON),
            ("GET /insights", insightsJSON),
            ("GET /month-focus", Self.json(["month": month, "focus": "Dormir 7 h par nuit"])),
            ("GET /month-goals", Self.json(["months": [["month": month, "goals": [
                ["label": "3 séances par semaine", "done": false],
                ["label": "Préparer mes déjeuners", "done": true],
            ]]]])),
            ("GET /gamification/summary", Self.json([
                "xp": ["total": 1_450, "level": 7, "xpIntoLevel": 150, "xpForNextLevel": 300, "nextLevelXp": 1_600, "progress": 0.5] as [String: Any],
                "lifetime": ["workoutsCompleted": 148, "firstWorkoutDate": today.adding(days: -420).rawValue] as [String: Any],
                "streaks": [["streakType": "logging", "currentCount": 12, "bestCount": 21, "lastSuccessDate": today.rawValue],
                            ["streakType": "workouts", "currentCount": 3, "bestCount": 6]],
            ])),
            ("GET /gamification/badges/catalog", Self.badgeCatalogJSON),
            ("GET /gamification/badges/me", badgesMeJSON),
            ("GET /gamification/unlocks/recent", recentUnlocksJSON),
            ("GET /gamification/objectives", Self.json(["objectives": [
                ["id": "o1", "title": "Squat à 80 kg", "metric": "e1rm_best_in_period", "metricRef": "ex-squat",
                 "period": "monthly", "target": 80, "current": 72.5],
                ["id": "o2", "title": "12 séances ce mois-ci", "metric": "workouts_count", "period": "monthly",
                 "target": 12, "current": 8],
            ]])),
            ("GET /social/feed", feedJSON),
            ("GET /social/friends", Self.json(["friends": Self.friends.map { ["friend": $0, "since": "2026-09-01T10:00:00.000Z"] }])),
            ("GET /social/friends/requests", Self.json(["received": [
                ["id": "r1", "from": ["id": "u-nora", "username": "nora", "displayName": "Nora"], "createdAt": stamp(today, "08:15")],
            ], "sent": [
                ["id": "r2", "to": ["id": "u-max", "username": "max", "displayName": "Max"],
                 "createdAt": stamp(today.adding(days: -3), "18:30"), "canRemind": true] as [String: Any],
            ]])),
            ("GET /social/notifications", notificationsJSON),
            ("GET /social/posts/p1/comments", Self.json(["comments": [
                ["id": "c1", "postId": "p1", "content": "Énorme, bravo !", "author": Self.friends[1], "createdAt": stamp(today, "07:40"),
                 "replies": [["id": "c2", "postId": "p1", "parentCommentId": "c1", "content": "Merci Hugo 🙏", "author": Self.friends[0],
                              "createdAt": stamp(today, "07:55")]]],
                ["id": "c3", "postId": "p1", "content": "Prochaine étape : 110 kg ?", "author": Self.friends[2], "createdAt": stamp(today, "08:20")],
            ]])),
            ("GET /social/posts/p2/comments", Self.json(["comments": [
                ["id": "c4", "postId": "p2", "content": "Respect pour la pluie 😅", "author": Self.friends[0],
                 "createdAt": stamp(today.adding(days: -1), "20:05")],
            ]])),
            ("GET /social/posts/p3/comments", Self.json(["comments": []])),
            // Comme le vrai serveur : Garmin et MyFitnessPal annoncés sans leurs accès (« Bientôt disponible »).
            ("GET /integrations", Self.json(["providers": [
                "appleHealth": ["connected": true, "lastSyncAt": stamp(today, "06:40"), "bridge": ["active": false]] as [String: Any],
                "garmin": ["connected": false, "configured": false],
                "myFitnessPal": ["connected": false, "configured": false],
            ] as [String: Any]])),
            ("GET /mcp/connections", Self.json(["connections": [
                ["id": "c1", "clientName": "ChatGPT", "scope": "read write", "createdAt": "2026-11-20T19:00:00.000Z"],
            ]])),
        ]
    }

    // MARK: Journée

    private var month: String { String(today.rawValue.prefix(7)) }

    /// Petit-déjeuner 420 kcal + déjeuner 690 kcal = 1 110 kcal ; objectif 2 100 → reste 990.
    private var dayJSON: String {
        Self.json([
            "date": today.rawValue, "hasEntry": true, "planLevel": "intermediate",
            "entry": [
                "id": 9_001, "date": today.rawValue, "kcalIn": 1_110, "kcalOut": 1_520, "balance": -410,
                "p": 72, "c": 128, "f": 34, "steps": 5_400, "water": 1.2, "weight": 66.8, "sleepHours": 7.2, "notes": "",
            ],
            "energy": ["kcalIn": 1_110, "tef": 111, "kcalOut": 1_520, "balance": -410, "activeKcal": 240],
            "goals": [
                "kcalIn": 2_100, "kcalInBase": 2_100, "kcalInAdaptiveBonus": 0, "kcalInAdaptive": false,
                "macros": ["proteinGoal": 130, "carbsGoal": 230, "fatGoal": 70],
                "activeKcal": 450, "totalOut": 2_350, "balance": -400, "steps": 8_000, "hydration": 2.5,
            ],
            "status": [
                "kcalIn": ["status": "under", "remaining": 990],
                // Comme le vrai serveur : la balance dit `achieved`, l'eau et les pas n'ont pas de statut.
                "balance": ["status": "achieved", "target": -400, "tolerance": 100, "percentage": 100],
            ],
        ])
    }

    /// 9 semaines d'entrées : poids en légère baisse (≈ −0,2 kg/semaine), énergie et pas plausibles.
    private var entriesJSON: String {
        var entries: [[String: Any]] = []
        for back in 0..<(9 * 7) {
            let day = today.adding(days: -back)
            let isToday = back == 0
            // Une pesée tous les deux jours, et ce matin.
            // La pesée du jour est celle de la journée (66,8 kg) : mêmes chiffres partout.
            let weight: Double? = isToday ? 66.8
                : (back % 2 == 0) ? (66.8 + Double(back) * 0.028 + (back % 4 == 0 ? 0.1 : -0.05)).rounded(to: 1) : nil
            var entry: [String: Any] = [
                "id": 9_001 - back, "date": day.rawValue,
                "kcalIn": isToday ? 1_110 : 1_950 + Double((back * 37) % 260),
                "kcalOut": isToday ? 1_520 : 2_250 + Double((back * 53) % 300),
                "steps": isToday ? 5_400 : 6_500 + Double((back * 911) % 5_000),
                "water": isToday ? 1.2 : 2.0 + Double(back % 4) * 0.2,
                "sleepHours": 6.8 + Double(back % 3) * 0.4,
            ]
            if let k = entry["kcalIn"] as? Double, let o = entry["kcalOut"] as? Double { entry["balance"] = k - o }
            if isToday { entry["balance"] = -410 }
            if let weight { entry["weight"] = weight }
            entries.append(entry)
        }
        return Self.json(entries)
    }

    private var goalHistoryJSON: String {
        Self.json(["history": [
            ["effectiveFrom": today.adding(days: -70).rawValue, "goals": ["kcalInGoal": 2_250, "stepGoal": 7_000]],
            ["effectiveFrom": today.adding(days: -28).rawValue, "goals": ["kcalInGoal": 2_100, "stepGoal": 8_000]],
        ]])
    }

    private var mealsJSON: String {
        Self.json([
            ["id": 501, "date": today.rawValue, "mealSlotKey": "breakfast", "name": "Petit-déjeuner",
             "items": [
                ["id": 5_011, "foodItemId": 88, "name": "Flocons d'avoine", "grams": 60, "kcal": 225, "protein": 8, "carbs": 36, "fat": 4],
                ["id": 5_012, "foodItemId": 4_012, "name": "Skyr nature", "brand": "Siggi's", "grams": 150, "kcal": 95, "protein": 16, "carbs": 6, "fat": 0],
                ["id": 5_013, "foodItemId": 77, "name": "Banane", "grams": 110, "kcal": 100, "protein": 1, "carbs": 23, "fat": 0],
             ],
             "totals": ["kcal": 420, "protein": 25, "carbs": 65, "fat": 4]],
            ["id": 502, "date": today.rawValue, "mealSlotKey": "lunch", "name": "Déjeuner",
             "items": [
                ["id": 5_021, "foodItemId": 901, "name": "Bowl poulet riz", "grams": 420, "kcal": 610, "protein": 44, "carbs": 58, "fat": 22],
                ["id": 5_022, "foodItemId": 64, "name": "Pomme", "grams": 150, "kcal": 80, "protein": 0, "carbs": 19, "fat": 0],
             ],
             "totals": ["kcal": 690, "protein": 47, "carbs": 63, "fat": 30]],
        ])
    }

    private var dataQualityJSON: String {
        Self.json(["issues": [
            ["id": "q1", "issueType": "outlier_value", "audience": "user", "severity": "warning", "status": "open",
             "entityType": "daily_entry", "entityId": today.adding(days: -6).rawValue,
             "payload": ["field": "weight", "value": 76.8, "previousValue": 66.9, "deltaKg": 9.9,
                         "previousDate": today.adding(days: -8).rawValue, "date": today.adding(days: -6).rawValue,
                         "source": "manual"]],
            ["id": "q2", "issueType": "missing_sync", "audience": "system", "severity": "warning", "status": "open",
             "entityType": "integration", "entityId": "apple-health", "payload": ["provider": "apple-health"]],
        ]])
    }

    private var insightsJSON: String {
        let lastWeek = weekStart.adding(days: -7)
        return Self.json(["insights": [
            ["id": "i-\(lastWeek.rawValue)", "periodType": "weekly", "periodStart": lastWeek.rawValue,
             "summary": "Belle régularité : 3 séances, 6 jours sur 7 dans ta cible calorique et un sommeil plus stable. "
                + "Le poids baisse doucement (−0,2 kg), au rythme prévu.",
             "highlights": ["3 séances faites", "Protéines au-dessus de 120 g 5 jours sur 7", "Record au squat : 77,5 kg"],
             "metrics": ["workouts": 3], "createdAt": stamp(weekStart, "07:00")],
        ]])
    }

    // MARK: Social et badges

    static let userID = "demo-camille"

    /// Léa et Hugo ont une photo, intégrée comme le fait l'app web (`data:image/png;base64`, 8×8 px : rien à
    /// télécharger, les captures restent hors ligne) ; Inès n'en a pas, pour montrer les initiales.
    static let leaAvatar = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAATklEQVR42mP4n5/4LS/nTU754+ymW1m9FzJmHE9fvC9tHQNW0S0puxiwiq5OPsqAVXRh4gUGrKIzEm4zYBXtj3/GgFW0NfYjA1bRmpg/AHB7dGWTIythAAAAAElFTkSuQmCC"
    static let hugoAvatar = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAATklEQVR42mPQXvLdcP5381k/bKb+cOr/4dH106/1Z0jDLwasopHVvxiwisaX/WLAKppa+JsBq2h29m8GrKIFab8ZsIqWJf5hwCpaE/MHAL08c0mqRKQfAAAAAElFTkSuQmCC"

    static let friends: [[String: Any]] = [
        ["id": "u-lea", "username": "lea", "displayName": "Léa", "avatarUrl": leaAvatar],
        ["id": "u-hugo", "username": "hugo", "displayName": "Hugo", "avatarUrl": hugoAvatar],
        ["id": "u-ines", "username": "ines", "displayName": "Inès"],
    ]

    private static let strangers: [[String: Any]] = [
        ["id": "u-nora", "username": "nora", "displayName": "Nora"],
        ["id": "u-max", "username": "max", "displayName": "Max"],
        ["id": "u-lea-m", "username": "leamartin", "displayName": "Léa Martin"],
    ]

    /// Recherche de personnes, profils et leurs publications (la réponse dépend de la personne demandée).
    func socialPeopleJSON(path: String, query: [String: String]) -> String? {
        let people = Self.friends + Self.strangers
        if path == "/social/users/search" {
            let text = query["q"] ?? ""
            let found = people.filter { person in
                ["username", "displayName"].contains { SearchMatcher.score(person[$0] as? String ?? "", query: text) != nil }
            }
            return Self.json(["users": found])
        }
        if path == "/social/posts", let id = query["userId"] {
            return Self.json(["posts": socialPosts.filter { ($0["actor"] as? [String: Any])?["id"] as? String == id }])
        }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 4, parts[0] == "social", parts[1] == "users", parts[3] == "activity-summary" else { return nil }
        let isSelf = parts[2] == Self.userID
        let isFriend = Self.friends.contains { $0["id"] as? String == parts[2] }
        let me: [String: Any] = ["id": Self.userID, "username": "camille", "displayName": "Camille"]
        guard var person = isSelf ? me : people.first(where: { $0["id"] as? String == parts[2] }) else { return nil }
        let visible = isSelf || isFriend
        if visible { person["bio"] = "Muscu et course à pied" }
        let badges = [
            earnedBadge("workouts_25", "25 séances", tier: "silver", daysAgo: 2, "18:50"),
            earnedBadge("first_pr", "Premier record", tier: "bronze", daysAgo: 40, "18:45"),
            earnedBadge("streak_7", "7 jours d'affilée", tier: "bronze", daysAgo: 60, "21:00"),
            earnedBadge("first_workout", "Première séance", tier: "bronze", daysAgo: 80, "18:30"),
        ]
        return Self.json([
            "profile": person,
            "relationship": ["isSelf": isSelf, "isFriend": visible, "status": isSelf ? "self" : isFriend ? "accepted" : "none"] as [String: Any],
            "access": ["visibility": "friends", "canViewDetails": visible] as [String: Any],
            "stats": visible ? (["workouts": 48, "badges": 9] as [String: Any]) as Any : NSNull() as Any,
            "streaks": visible ? [["streakType": "logging", "currentCount": 6, "bestCount": 21] as [String: Any]] : [],
            "badges": visible ? badges : [],
        ] as [String: Any])
    }

    private var feedJSON: String {
        let yesterday = today.adding(days: -1)
        let posts: [[String: Any]] = [
            ["id": "p1", "author": Self.friends[0], "content": "Premier 100 kg au soulevé de terre 🎉", "visibility": "friends",
             "mediaUrls": [], "commentCount": 3, "createdAt": stamp(today, "07:10"),
             "reactions": ["counts": ["fire": 4, "strong": 2], "mine": ["fire"]],
             "workout": ["sessionId": "lea-s1", "name": "Jambes", "totalVolumeKg": 6_240, "prCount": 1,
                         "energy": ["activeCalories": 430]]],
            ["id": "p2", "author": Self.friends[1], "content": "10 km ce matin, sous la pluie mais content.", "visibility": "friends",
             "mediaUrls": [], "commentCount": 1, "createdAt": stamp(yesterday, "19:45"),
             "reactions": ["counts": ["like": 3], "mine": []]],
            ["id": "p3", "author": Self.friends[2], "content": "Semaine complète : 4 séances sur 4 ✅", "visibility": "friends",
             "mediaUrls": [], "commentCount": 0, "createdAt": stamp(yesterday, "12:30"),
             "reactions": ["counts": ["strong": 5, "fire": 1], "mine": ["strong"]]],
        ]
        return Self.json(["items": posts.map { ["id": "f-\($0["id"]!)", "type": "post", "createdAt": $0["createdAt"]!, "post": $0] },
                          "nextCursor": NSNull(), "hasMore": false])
    }

    private var notificationsJSON: String {
        Self.json(["notifications": [
            ["id": "n1", "type": "reaction", "actor": Self.friends[0], "postId": "p0", "readAt": NSNull(),
             "createdAt": stamp(today, "08:02"), "message": "Léa a réagi à ta séance"],
            ["id": "n2", "type": "friend_request", "actor": ["id": "u-nora", "username": "nora", "displayName": "Nora"],
             "readAt": NSNull(), "createdAt": stamp(today, "08:15")],
            ["id": "n3", "type": "comment", "actor": Self.friends[1], "postId": "p0", "readAt": stamp(today.adding(days: -1), "21:00"),
             "createdAt": stamp(today.adding(days: -1), "20:40"), "message": "Hugo a commenté : « Bien joué ! »"],
            // Sans auteur : la ligne montre la pastille du badge, pas un avatar vide.
            ["id": "n4", "type": "badge_unlocked", "readAt": stamp(today.adding(days: -2), "19:00"),
             "createdAt": stamp(today.adding(days: -2), "18:50"),
             "payload": ["badgeKey": "workouts_25", "badgeName": "25 séances", "tier": "silver"]],
        ]])
    }

    static let badgeCatalogJSON = json(["badges": badgeCatalog])

    private static let badgeCatalog: [[String: Any]] = [
        ["key": "first_workout", "title": "Première séance", "description": "Termine ta première séance.", "tier": "bronze"],
        ["key": "streak_7", "title": "7 jours d'affilée", "description": "Note ta journée 7 jours de suite.", "tier": "bronze"],
        ["key": "workouts_25", "title": "25 séances", "description": "Termine 25 séances.", "tier": "silver"],
        ["key": "first_pr", "title": "Premier record", "description": "Bats un de tes records.", "tier": "bronze"],
        ["key": "workouts_100", "title": "100 séances", "description": "Termine 100 séances.", "tier": "gold"],
        ["key": "streak_30", "title": "30 jours d'affilée", "description": "Note ta journée 30 jours de suite.", "tier": "gold"],
        ["key": "perfect_weeks_1", "title": "Sept sur sept", "description": "Renseigne les 7 jours d'une même semaine.",
         "metric": "perfect_weeks", "ruleValue": 1, "tier": "bronze", "xpReward": 50],
        ["key": "early_workouts_5", "title": "Lève-tôt", "description": "5 séances commencées avant 7 h.",
         "metric": "early_workouts", "ruleValue": 5, "tier": "bronze", "xpReward": 50],
        ["key": "workout_months_12", "title": "Tour du calendrier", "description": "Au moins une séance dans chacun des 12 mois.",
         "metric": "workout_months", "ruleValue": 12, "tier": "gold", "xpReward": 250],
        ["key": "workout_on_10_31", "title": "Séance d'enfer", "description": "Une séance le jour d'Halloween.",
         "metric": "workout_on_10_31", "ruleValue": 1, "tier": "silver", "xpReward": 100, "secret": true],
        ["key": "workout_on_12_25", "title": "Séance de Noël", "description": "Une séance le 25 décembre : le plus beau des cadeaux.",
         "metric": "workout_on_12_25", "ruleValue": 1, "tier": "gold", "xpReward": 250, "secret": true],
        ["key": "max_workouts_day", "title": "Doublé", "description": "Deux séances dans la même journée.",
         "metric": "max_workouts_day", "ruleValue": 2, "tier": "silver", "xpReward": 100, "secret": true],
    ]

    private var badgesMeJSON: String {
        Self.json(["badges": [
            earnedBadge("first_workout", "Première séance", tier: "bronze", daysAgo: 80, "18:30"),
            earnedBadge("streak_7", "7 jours d'affilée", tier: "bronze", daysAgo: 60, "21:00"),
            earnedBadge("first_pr", "Premier record", tier: "bronze", daysAgo: 40, "18:45"),
            earnedBadge("workouts_25", "25 séances", tier: "silver", daysAgo: 2, "18:50"),
            earnedBadge("perfect_weeks_1", "Sept sur sept", tier: "bronze", daysAgo: 55, "21:10"),
            earnedBadge("workout_on_10_31", "Séance d'enfer", tier: "silver", daysAgo: 50, "19:20"),
        ]])
    }

    /// Un badge gagné, emballé comme par le serveur (`badge` = la fiche du catalogue).
    private func earnedBadge(_ key: String, _ name: String, tier: String, daysAgo: Int, _ time: String) -> [String: Any] {
        ["id": "ub-\(key)", "earnedAt": stamp(today.adding(days: -daysAgo), time), "context": [String: Any](),
         "badge": ["key": key, "name": name, "tier": tier] as [String: Any]]
    }

    private var recentUnlocksJSON: String {
        Self.json(["unlocks": [
            ["kind": "badge", "id": "badge:ub-workouts_25", "at": stamp(today.adding(days: -2), "18:50"),
             "badge": ["key": "workouts_25", "name": "25 séances", "tier": "silver"] as [String: Any]] as [String: Any],
            ["kind": "level_up", "id": "event:lvl-7", "at": stamp(today.adding(days: -5), "19:10"), "level": 7] as [String: Any],
            ["kind": "objective", "id": "event:obj-1", "at": stamp(today.adding(days: -9), "20:00"),
             "title": "Objectif accompli: 12 séances ce mois-ci", "xp": 50] as [String: Any],
            ["kind": "objective", "id": "event:obj-2", "at": stamp(today.adding(days: -14), "20:00"),
             "title": "Objectif accompli: 3 séances cette semaine", "xp": 20] as [String: Any],
            ["kind": "objective", "id": "event:obj-3", "at": stamp(today.adding(days: -21), "20:00"),
             "title": "Objectif accompli: 3 séances cette semaine", "xp": 20] as [String: Any],
        ]])
    }

    // MARK: Statique

    static let profileJSON = json([
        "id": userID, "username": "camille", "displayName": "Camille", "firstName": "Camille",
        "socialVisibility": "friends", "sex": "female", "birthDate": "1993-05-14", "heightCm": 168,
        "currentWeightKg": 66.8, "currentWeightSource": "journal", "referenceWeightKg": 68.4,
        "goalType": "lose", "targetWeightKg": 63, "weeklyTargetKg": -0.3, "activityLevel": "moderate",
        "trainingDaysPerWeek": 3, "experienceLevel": "intermediate", "timezone": "Europe/Paris",
        "units": "metric", "language": "fr", "dateFormat": "dmy", "onboardingCompleted": true,
    ])

    static let settingsJSON = json([
        "kcalInGoal": 2_100, "autoKcalGoal": true, "proteinGoal": 130, "carbsGoal": 230, "fatGoal": 70,
        "macroGoalMode": "grams", "stepGoal": 8_000, "hydrationGoal": 2.5, "basalMetabolism": 1_420, "kcalPerStep": 0.04,
        "outGoalMode": "deficit", "deficitTarget": 400,
        "goalPlan": ["level": "intermediate", "kcalInMode": "adaptive", "macroMode": "floors", "proteinFloor": 1.8, "proteinFloorUnit": "g/kg"],
        "mealSlots": [
            ["key": "breakfast", "label": "Petit-déjeuner"],
            ["key": "lunch", "label": "Déjeuner"],
            ["key": "snack", "label": "Goûter"],
            ["key": "dinner", "label": "Dîner"],
        ],
    ])

    static let foodHistoryJSON = json(["items": [
        ["food": ["id": 4_012, "name": "Skyr nature", "brand": "Siggi's", "kcalPer100g": 63, "proteinPer100g": 11, "carbsPer100g": 4,
                  "fatPer100g": 0.2, "portions": [["label": "1 pot", "grams": 150]], "source": "off"],
         "count": 24, "lastUsedAt": "2026-12-16T07:30:00.000Z", "grams": 150],
        ["food": ["id": 88, "name": "Flocons d'avoine", "kcalPer100g": 375, "proteinPer100g": 13.5, "carbsPer100g": 60,
                  "fatPer100g": 7, "portions": [["label": "1 bol", "grams": 60]], "source": "catalog"],
         "count": 21, "lastUsedAt": "2026-12-16T07:30:00.000Z", "grams": 60],
        ["food": ["id": 77, "name": "Banane", "kcalPer100g": 89, "proteinPer100g": 1.1, "carbsPer100g": 20.5, "fatPer100g": 0.3,
                  "portions": [["label": "1 banane", "grams": 110]], "source": "catalog"],
         "count": 18, "lastUsedAt": "2026-12-15T16:00:00.000Z", "grams": 110],
        ["food": ["id": 64, "name": "Pomme", "kcalPer100g": 52, "proteinPer100g": 0.3, "carbsPer100g": 12.5, "fatPer100g": 0.2,
                  "portions": [["label": "1 pomme", "grams": 150]], "source": "catalog"],
         "count": 15, "lastUsedAt": "2026-12-16T12:45:00.000Z", "grams": 150],
        ["food": ["id": 120, "name": "Blanc de poulet cuit", "kcalPer100g": 150, "proteinPer100g": 31, "carbsPer100g": 0,
                  "fatPer100g": 3, "portions": [], "source": "catalog"],
         "count": 12, "lastUsedAt": "2026-12-15T12:30:00.000Z", "grams": 150],
        ["food": ["id": 140, "name": "Riz basmati cuit", "kcalPer100g": 130, "proteinPer100g": 2.7, "carbsPer100g": 28,
                  "fatPer100g": 0.3, "portions": [], "source": "catalog"],
         "count": 11, "lastUsedAt": "2026-12-15T12:30:00.000Z", "grams": 180],
        ["food": ["id": 901, "name": "Bowl poulet riz", "kcalPer100g": 145, "proteinPer100g": 10.5, "carbsPer100g": 13.8,
                  "fatPer100g": 5.2, "portions": [["label": "1 bowl", "grams": 420]], "source": "manual", "userId": userID],
         "count": 6, "lastUsedAt": "2026-12-16T12:45:00.000Z", "grams": 420],
    ]])

    static let recipesJSON = json(["recipes": [
        ["id": 901, "name": "Bowl poulet riz", "servings": 2,
         "ingredients": [["foodItemId": 120, "quantity": 300, "name": "Blanc de poulet cuit"],
                         ["foodItemId": 140, "quantity": 360, "name": "Riz basmati cuit"]],
         "kcalPer100g": 145, "proteinPer100g": 10.5, "carbsPer100g": 13.8, "fatPer100g": 5.2,
         "portions": [["label": "1 bowl", "grams": 420]]],
        ["id": 902, "name": "Porridge banane", "servings": 1,
         "ingredients": [["foodItemId": 88, "quantity": 60, "name": "Flocons d'avoine"],
                         ["foodItemId": 77, "quantity": 110, "name": "Banane"]],
         "kcalPer100g": 190, "proteinPer100g": 5.4, "carbsPer100g": 34, "fatPer100g": 2.7,
         "portions": [["label": "1 bol", "grams": 330]]],
    ]])

    static let exercises: [[String: Any]] = [
        ["id": "ex-bench", "key": "gv-0025", "name": "Développé couché", "category": "strength", "primaryMuscle": "chest", "equipment": "barbell", "defaultUnit": "kg"],
        ["id": "ex-ohp", "key": "gv-1457", "name": "Développé militaire", "category": "strength", "primaryMuscle": "shoulders", "equipment": "barbell", "defaultUnit": "kg"],
        ["id": "ex-dips", "key": "gv-0814", "name": "Dips", "category": "strength", "primaryMuscle": "triceps", "equipment": "bodyweight", "defaultUnit": "kg"],
        ["id": "ex-row", "key": "gv-0027", "name": "Rowing barre", "category": "strength", "primaryMuscle": "back", "equipment": "barbell", "defaultUnit": "kg"],
        ["id": "ex-pullup", "key": "pull_up", "name": "Tractions", "category": "strength", "primaryMuscle": "back", "equipment": "bodyweight", "defaultUnit": "kg"],
        ["id": "ex-curl", "key": "gv-0294", "name": "Curl haltères", "category": "strength", "primaryMuscle": "biceps", "equipment": "dumbbell", "defaultUnit": "kg"],
        ["id": "ex-squat", "key": "gv-0043", "name": "Squat", "category": "strength", "primaryMuscle": "quads", "equipment": "barbell", "defaultUnit": "kg"],
        ["id": "ex-rdl", "key": "gv-0085", "name": "Soulevé de terre roumain", "category": "strength", "primaryMuscle": "hamstrings", "equipment": "barbell", "defaultUnit": "kg"],
        ["id": "ex-lunge", "key": "gv-0336", "name": "Fentes", "category": "strength", "primaryMuscle": "quads", "equipment": "dumbbell", "defaultUnit": "kg"],
        ["id": "ex-plank", "key": "plank", "name": "Gainage", "category": "core", "primaryMuscle": "abs", "equipment": "bodyweight", "defaultUnit": "sec"],
        ["id": "ex-run", "key": "treadmill", "name": "Tapis de course", "category": "cardio", "primaryMuscle": "cardio", "equipment": "machine", "defaultUnit": "km"],
    ]

    static let exercisesJSON = json(["exercises": exercises])

    static let routinesJSON: String = {
        func exercise(_ id: String, _ exerciseId: String, _ index: Int, sets: Int, min: Int, max: Int, rest: Int) -> [String: Any] {
            let ex = exercises.first { ($0["id"] as? String) == exerciseId } ?? [:]
            return ["id": id, "exerciseId": exerciseId, "name": ex["name"] ?? "", "orderIndex": index, "targetSets": sets,
                    "repRangeMin": min, "repRangeMax": max, "restSecDefault": rest, "exercise": ex]
        }
        return json(["routines": [[
            "id": "routine-ppl", "name": "Push · Pull · Jambes", "description": "Trois séances par semaine.", "archived": false,
            "days": [
                ["id": "day-push", "routineId": "routine-ppl", "name": "Push", "dayIndex": 0, "exercises": [
                    exercise("re-1", "ex-bench", 0, sets: 4, min: 6, max: 8, rest: 150),
                    exercise("re-2", "ex-ohp", 1, sets: 3, min: 8, max: 10, rest: 120),
                    exercise("re-3", "ex-dips", 2, sets: 3, min: 8, max: 12, rest: 90),
                ]],
                ["id": "day-pull", "routineId": "routine-ppl", "name": "Pull", "dayIndex": 1, "exercises": [
                    exercise("re-4", "ex-row", 0, sets: 4, min: 6, max: 8, rest: 150),
                    exercise("re-5", "ex-pullup", 1, sets: 3, min: 6, max: 10, rest: 120),
                    exercise("re-6", "ex-curl", 2, sets: 3, min: 10, max: 12, rest: 75),
                ]],
                ["id": "day-legs", "routineId": "routine-ppl", "name": "Jambes", "dayIndex": 2, "exercises": [
                    exercise("re-7", "ex-squat", 0, sets: 4, min: 5, max: 8, rest: 180),
                    exercise("re-8", "ex-rdl", 1, sets: 3, min: 8, max: 10, rest: 150),
                    exercise("re-9", "ex-lunge", 2, sets: 3, min: 10, max: 12, rest: 90),
                ]],
            ],
        ]]])
    }()

    // MARK: Outils

    private func stamp(_ day: DayKey, _ time: String) -> String { "\(day.rawValue)T\(time):00.000Z" }

    static func json(_ value: Any) -> String {
        // Les valeurs viennent de littéraux : la sérialisation ne peut pas échouer.
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
}

private extension Double {
    func rounded(to places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
