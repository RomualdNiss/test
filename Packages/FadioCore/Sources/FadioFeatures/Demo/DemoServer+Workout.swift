import Foundation

// Réponses de démo du lot Workout (refonte). Ce fichier appartient à ce lot seul.
// Formes du serveur FitTrack de référence (`server/repositories/fittrackRepo.mjs`) :
// - catalogue : `primaryMuscles`, `secondaryMuscles`, `nameEn`, `target` (les clés sont celles des dessins embarqués) ;
// - progression : `{ exercise (avec consignes), points[{ entryDate, bestE1rmKg, sets }], prs }` ;
// - records : `{ prs: [{ prType, value, unit, achievedAt }] }` ;
// - charge : `{ from, to, sessions: [{ sessionId, entryDate, volumeKg, sets, byMuscle }] }`.
// Les séances terminées de `DemoData.sessions` (Push, Pull, Jambes) ont toutes leur détail.

extension DemoData {
    func workoutResponses() -> [(String, String)] {
        var responses: [(String, String)] = [
            ("GET /workouts/exercises", Self.json(["exercises": Self.workoutCatalog])),
            ("GET /workouts/exercise-preferences", #"{"units":{},"labels":{}}"#),
            ("GET /workouts/prs", Self.json(["prs": workoutRecords])),
            ("GET /workouts/load-summary", workoutLoadJSON),
        ]
        for exercise in Self.workoutCatalog {
            guard let id = exercise["id"] as? String else { continue }
            responses.append(("GET /workouts/progression/exercises/\(id)", workoutProgressionJSON(id)))
        }
        for session in sessions {
            responses.append(("GET /workouts/sessions/\(session.id)", workoutSessionJSON(session)))
        }
        return responses
    }

    // MARK: Catalogue

    /// Le catalogue commun (mêmes 11 exercices) enrichi des champs de la fiche.
    /// « Remplacer » y trouve Rowing ↔ Tractions (dos) et Squat ↔ Fentes (quadriceps).
    static var workoutCatalog: [[String: Any]] {
        let extra: [String: (en: String, secondary: [String])] = [
            "ex-bench": ("barbell bench press", ["triceps", "shoulders"]),
            "ex-ohp": ("barbell overhead press", ["triceps", "traps"]),
            "ex-dips": ("chest dip", ["chest", "shoulders"]),
            "ex-row": ("barbell bent over row", ["biceps", "forearms"]),
            "ex-pullup": ("pull-up", ["biceps", "forearms"]),
            "ex-curl": ("dumbbell biceps curl", ["forearms"]),
            "ex-squat": ("barbell full squat", ["glutes", "hamstrings", "calves"]),
            "ex-rdl": ("barbell romanian deadlift", ["glutes", "back"]),
            "ex-lunge": ("dumbbell lunge", ["glutes", "hamstrings"]),
            "ex-plank": ("front plank", ["shoulders"]),
            "ex-run": ("treadmill run", []),
        ]
        let list: [[String: Any]] = exercises.map { base in
            var item = base
            if let id = base["id"] as? String, let more = extra[id] {
                item["nameEn"] = more.en
                item["secondaryMuscles"] = more.secondary
                item["target"] = base["primaryMuscle"] ?? ""
                if let primary = base["primaryMuscle"] as? String { item["primaryMuscles"] = [primary] }
                item["isGlobal"] = true
            }
            return item
        }
        return list
    }

    /// Consignes (multilingues, comme le jeu de données du catalogue) des exercices de démo.
    private static let workoutInstructions: [String: (fr: [String], en: [String])] = [
        "ex-bench": (["Allonge-toi, les yeux sous la barre, pieds à plat et omoplates serrées.",
                      "Prise un peu plus large que les épaules, descends la barre au bas des pectoraux.",
                      "Coudes à environ 45° du corps, touche sans rebondir.",
                      "Pousse en expirant jusqu'aux bras tendus, sans décoller les fesses."],
                     ["Lie on the bench with your eyes under the bar, feet flat and shoulder blades squeezed.",
                      "Grip slightly wider than shoulders and lower the bar to your lower chest.",
                      "Keep elbows about 45° from your body; touch without bouncing.",
                      "Press up while breathing out until your arms are straight."]),
        "ex-squat": (["Barre sur les trapèzes, pieds largeur d'épaules, pointes un peu ouvertes.",
                      "Inspire et gaine, puis descends les hanches en arrière.",
                      "Genoux dans l'axe des pieds, descends au moins à la parallèle.",
                      "Remonte en poussant dans tout le pied, dos neutre."],
                     ["Bar on your upper back, feet shoulder-width apart, toes slightly out.",
                      "Breathe in and brace, then sit your hips back.",
                      "Knees track over your toes; go at least to parallel.",
                      "Drive up through the whole foot with a neutral back."]),
        "ex-pullup": (["Prise en pronation un peu plus large que les épaules, bras tendus.",
                       "Abaisse les épaules et serre les omoplates avant de tirer.",
                       "Tire jusqu'au menton au-dessus de la barre, coudes vers les côtes.",
                       "Redescends contrôlé jusqu'aux bras tendus."],
                      ["Overhand grip slightly wider than shoulders, arms straight.",
                       "Pull your shoulders down and squeeze your shoulder blades first.",
                       "Pull until your chin clears the bar, elbows to your ribs.",
                       "Lower under control to straight arms."]),
    ]

    private static func instructionsFor(_ id: String, name: String) -> (fr: [String], en: [String]) {
        if let known = workoutInstructions[id] { return known }
        return (["Mets-toi en place et gaine-toi avant chaque répétition.",
                 "Fais le mouvement sur toute l'amplitude, sans élan.",
                 "Contrôle la descente, puis expire sur l'effort."],
                ["Set up and brace before every rep.",
                 "Move through the full range of motion, without momentum.",
                 "Control the lowering phase and breathe out on the effort."])
    }

    // MARK: Séances

    /// Les exercices de chaque jour (exercice, séries, répétitions, charge de départ il y a 8 semaines).
    private static let workoutDays: [String: [(id: String, sets: Int, reps: Int, kg: Double)]] = [
        "Push": [("ex-bench", 4, 8, 37.5), ("ex-ohp", 3, 10, 22.5), ("ex-dips", 3, 12, 0)],
        "Pull": [("ex-row", 4, 8, 37.5), ("ex-pullup", 3, 8, 0), ("ex-curl", 3, 12, 8)],
        "Jambes": [("ex-squat", 4, 6, 60), ("ex-rdl", 3, 10, 50), ("ex-lunge", 3, 12, 10)],
    ]

    /// Le développé militaire ne monte pas : la démo montre une charge qui bloque.
    private static let stalledStartKg = 22.5

    /// La charge d'une séance : +2,5 kg toutes les deux semaines sur les mouvements à la barre.
    private func workoutWeight(_ start: Double, on day: DayKey) -> Double {
        guard start > 0 else { return 0 }
        if start == Self.stalledStartKg { return start }
        let weeks = max(0, 8 - sessionsWeeksAgo(day))
        let step = start >= 30 ? 2.5 : 1
        return start + Double(weeks / 2) * step
    }

    private func sessionsWeeksAgo(_ day: DayKey) -> Int {
        var count = 0
        var start = weekStart
        while day < start, count < 20 {
            start = start.adding(days: -7)
            count += 1
        }
        return count
    }

    private var completedWorkoutSessions: [Session] {
        sessions.filter { $0.status == "completed" }
    }

    func fullSessionsJSON(_ list: [Session]) -> String {
        Self.json(["sessions": list.map(workoutSessionObject)])
    }

    private func workoutSessionJSON(_ session: Session) -> String {
        Self.json(["session": workoutSessionObject(session)])
    }

    private func workoutSessionObject(_ session: Session) -> [String: Any] {
        let plan = Self.workoutDays[session.name] ?? []
        let done = session.status == "completed"
        var exercises: [[String: Any]] = plan.enumerated().map { entry in
            let index = entry.offset
            let item = entry.element
            let name = Self.exercises.first { ($0["id"] as? String) == item.id }?["name"] as? String ?? ""
            let weight = workoutWeight(item.kg, on: session.day)
            let sets: [[String: Any]] = (0..<item.sets).map { setIndex in
                ["id": "\(session.id)-\(item.id)-\(setIndex)", "setIndex": setIndex, "reps": item.reps,
                 "weightKg": weight, "setType": "normal", "completed": done]
            }
            // La séance prévue est un triset : la démo (et les captures) montrent le tour en entier.
            // Une séance faite finit par un superset (les deux derniers exercices).
            let isGrouped = !done || index > 0
            var object: [String: Any] = ["id": "\(session.id)-\(item.id)", "exerciseId": item.id, "name": name, "orderIndex": index,
                                         "targetSets": item.sets, "restSecDefault": done && index > 0 ? 90 : 120,
                                         "supersetGroup": isGrouped ? "A" as Any : NSNull() as Any, "sets": sets]
            // Comme le serveur : la fiche du catalogue, pour les muscles travaillés.
            if done, let info = Self.workoutCatalog.first(where: { ($0["id"] as? String) == item.id }) { object["exercise"] = info }
            return object
        }
        // Le jour « Pull » finit par une course : du cardio dans une séance de musculation.
        if done, session.name == "Pull" {
            let run: [String: Any] = ["id": "\(session.id)-run-0", "setIndex": 0, "setType": "normal", "completed": true,
                                      "reps": 0, "weightKg": 0, "durationSec": 1_110, "distanceKm": 3.4, "avgHr": 148, "maxHr": 171,
                                      "caloriesBurned": 245, "elevationGainM": 22]
            exercises.append(["id": "\(session.id)-run", "name": "Course à pied", "orderIndex": plan.count, "targetSets": 1,
                              "supersetGroup": NSNull(), "sets": [run]])
        }
        // La séance prévue finit par un tapis, pour montrer le chrono et la fin de séance avec du cardio.
        if !done {
            let lap: [String: Any] = ["id": "\(session.id)-run-0", "setIndex": 0, "setType": "normal", "completed": false]
            exercises.append(["id": "\(session.id)-run", "exerciseId": "ex-run", "name": "Tapis de course", "category": "cardio",
                              "orderIndex": plan.count, "targetSets": 1, "supersetGroup": NSNull(), "sets": [lap]])
        }
        var object: [String: Any] = ["id": session.id, "name": session.name, "entryDate": session.day.rawValue,
                                     "status": session.status, "sourceRoutineId": "routine-ppl", "exercises": exercises]
        if let routineDayId = session.routineDayId { object["sourceRoutineDayId"] = routineDayId }
        if let duration = session.durationSec {
            object["durationSec"] = duration
            object["startedAt"] = "\(session.day.rawValue)T17:30:00.000Z"
            object["finishedAt"] = "\(session.day.rawValue)T18:30:00.000Z"
        }
        return object
    }

    // MARK: Progression et records

    private func workoutProgressionJSON(_ exerciseId: String) -> String {
        let catalogItem = Self.workoutCatalog.first { ($0["id"] as? String) == exerciseId } ?? ["id": exerciseId]
        var exercise = catalogItem
        let steps = Self.instructionsFor(exerciseId, name: catalogItem["name"] as? String ?? "")
        exercise["instructionSteps"] = ["fr": steps.fr, "en": steps.en]
        exercise["instructions"] = ["fr": steps.fr.joined(separator: "\n"), "en": steps.en.joined(separator: "\n")]
        exercise["instructionsShort"] = steps.fr.first ?? ""

        var points: [[String: Any]] = []
        for session in completedWorkoutSessions.sorted(by: { $0.day < $1.day }) {
            guard let item = (Self.workoutDays[session.name] ?? []).first(where: { $0.id == exerciseId }) else { continue }
            let weight = workoutWeight(item.kg, on: session.day)
            let e1rm = weight > 0 ? ((weight * (1 + Double(item.reps) / 30)) * 1000).rounded() / 1000 : 0
            let sets: [[String: Any]] = (0..<item.sets).map { index in
                ["setIndex": index, "reps": item.reps, "weightKg": weight, "isWarmup": false]
            }
            points.append(["sessionId": session.id, "entryDate": session.day.rawValue, "sessionName": session.name,
                           "status": "completed", "totalSets": item.sets, "totalReps": item.sets * item.reps,
                           "totalVolumeKg": weight * Double(item.sets * item.reps), "bestWeightKg": weight,
                           "bestReps": item.reps, "bestE1rmKg": e1rm, "sets": sets])
        }
        let prs = workoutRecords.filter { ($0["exerciseId"] as? String) == exerciseId }
        return Self.json(["exercise": exercise, "points": points, "prs": prs])
    }

    /// Un record par exercice à la barre : la dernière séance de chacun (la charge monte toutes les deux semaines).
    private var workoutRecords: [[String: Any]] {
        var result: [[String: Any]] = []
        for (dayName, plan) in Self.workoutDays.sorted(by: { $0.key < $1.key }) {
            guard let last = completedWorkoutSessions.filter({ $0.name == dayName }).max(by: { $0.day < $1.day }) else { continue }
            for item in plan where item.kg > 0 {
                let weight = workoutWeight(item.kg, on: last.day)
                let exercise = Self.workoutCatalog.first { ($0["id"] as? String) == item.id } ?? [:]
                result.append(["id": "pr-\(item.id)-weight", "exerciseId": item.id, "exercise": exercise,
                               "prType": "max_weight_kg", "value": weight, "unit": "kg",
                               "sessionId": last.id, "achievedAt": "\(last.day.rawValue)T18:20:00.000Z"])
                let e1rm = ((weight * (1 + Double(item.reps) / 30)) * 10).rounded() / 10
                result.append(["id": "pr-\(item.id)-e1rm", "exerciseId": item.id, "exercise": exercise,
                               "prType": "best_e1rm_kg", "value": e1rm, "unit": "kg",
                               "sessionId": last.id, "achievedAt": "\(last.day.rawValue)T18:20:00.000Z"])
            }
        }
        return result.sorted { ($0["achievedAt"] as? String ?? "") > ($1["achievedAt"] as? String ?? "") }
    }

    // MARK: Charge

    private var workoutLoadJSON: String {
        let muscleOf: [String: String] = ["ex-bench": "chest", "ex-ohp": "shoulders", "ex-dips": "arms", "ex-row": "back",
                                          "ex-pullup": "back", "ex-curl": "arms", "ex-squat": "legs", "ex-rdl": "legs", "ex-lunge": "legs"]
        let list: [[String: Any]] = completedWorkoutSessions.sorted(by: { $0.day < $1.day }).map { session in
            let plan = Self.workoutDays[session.name] ?? []
            var volume: Double = 0
            var sets = 0
            var reps = 0
            var byMuscle: [String: (sets: Int, volume: Double)] = [:]
            for item in plan {
                let weight = workoutWeight(item.kg, on: session.day)
                let v = weight * Double(item.sets * item.reps)
                volume += v
                sets += item.sets
                reps += item.sets * item.reps
                let group = muscleOf[item.id] ?? "other"
                let current = byMuscle[group] ?? (0, 0)
                byMuscle[group] = (current.sets + item.sets, current.volume + v)
            }
            let muscles: [[String: Any]] = byMuscle.keys.sorted().map { key in
                ["group": key, "sets": byMuscle[key]?.sets ?? 0, "volumeKg": byMuscle[key]?.volume ?? 0]
            }
            return ["sessionId": session.id, "entryDate": session.day.rawValue, "name": session.name, "isCardio": false,
                    "durationSec": session.durationSec ?? 3_600, "volumeKg": volume, "sets": sets, "workSets": sets,
                    "reps": reps, "avgRpe": 7.5, "maxRpe": 9, "rpeSets": sets, "distanceKm": 0,
                    "cardio": ["sets": 0, "durationSec": 0, "distanceKm": 0], "byMuscle": muscles, "exercises": []]
        }
        return Self.json(["from": weekStart.adding(days: -49).rawValue, "to": today.rawValue, "sessions": list])
    }
}
