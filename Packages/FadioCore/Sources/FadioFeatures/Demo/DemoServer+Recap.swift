import Foundation

// Réponses de démo de « Mes stats » : les totaux des séances, et une année remplie quand on demande
// exactement une semaine, un mois ou une année (les autres écrans gardent leurs neuf semaines).

extension DemoData {
    /// La période demandée, si la requête en couvre une exactement.
    private func recapPeriod(_ query: [String: String]) -> RecapPeriod? {
        guard let from = query["from"].flatMap(DayKey.init), let to = query["to"].flatMap(DayKey.init) else { return nil }
        return ShareRecapPeriod.allCases.map { RecapPeriod($0, containing: from) }.first { $0.start == from && $0.end == to }
    }

    /// Les totaux que l'API calcule pour un résumé de séance (`totals`, `stats`).
    func recapTotals(for session: Session) -> [String: Any] {
        guard session.status == "completed", let seconds = session.durationSec else { return [:] }
        let seed = session.day.day + session.day.month * 3
        let isRun = session.name == "Course"
        return [
            "totals": [
                "caloriesBurned": 380 + seconds / 60, "durationSec": seconds, "durationMin": seconds / 60, "steps": 0,
                "volumeKg": isRun ? 0 : 5_200 + seed * 95, "distanceKm": isRun ? 6.4 : 0,
                "sets": isRun ? 0 : 18 + seed % 5, "reps": isRun ? 0 : 160 + seed,
                "avgHr": 128 + seed % 9, "maxHr": 162 + seed % 14,
            ] as [String: Any],
            "stats": ["prCount": seed % 6 == 0 ? 1 : 0],
        ]
    }

    /// Les séances de la période : celles de la démo, précédées d'un historique plus ancien.
    func recapSessionsJSON(matching query: [String: String]) -> String? {
        guard query["status"] == nil, let period = recapPeriod(query) else { return nil }
        let known = sessions(matching: query)
        let oldest = sessions.map(\.day).min() ?? today
        var older: [Session] = []
        for day in period.days.reversed() where day < oldest {
            let week = day.day / 7
            // Trois ou quatre séances par semaine, et une semaine de pause de temps en temps.
            let name: String
            switch RecapPeriod.mondayIndex(of: day) {
            case 0: name = "Push"
            case 2: name = "Pull"
            case 4 where day.month % 4 != 0: name = "Jambes"
            case 5 where week % 2 == 0: name = "Course"
            default: continue
            }
            if day.month % 5 == 2, week == 1 { continue }
            older.append(Session(id: "s-\(day.rawValue)", name: name, day: day, status: "completed",
                                 durationSec: 3_000 + (day.day % 5) * 300, routineDayId: nil))
        }
        return sessionsJSON(known + older)
    }

    /// Le journal de la période : celui de la démo (`base`), précédé de journées plus anciennes.
    func recapEntriesJSON(matching query: [String: String], base: Data) -> String? {
        guard let period = recapPeriod(query),
              let list = (try? JSONSerialization.jsonObject(with: base)) as? [[String: Any]] else { return nil }
        var kept: [[String: Any]] = []
        var known: Set<String> = []
        for entry in list {
            guard let date = entry["date"] as? String, let day = DayKey(date) else { continue }
            known.insert(date)
            if period.contains(day) { kept.append(entry) }
        }
        for day in period.days where day < today && !known.contains(day.rawValue) {
            let back = DayMath.days(from: day, to: today)
            // Un jour sur neuf n'est pas noté.
            if back % 9 == 0 { continue }
            var entry: [String: Any] = [
                "id": 9_001 - back, "date": day.rawValue,
                "kcalIn": 1_980 + (back * 37) % 280, "kcalOut": 2_240 + (back * 53) % 310,
                "p": 108 + back % 24, "c": 205 + back % 40, "f": 62 + back % 14,
                "steps": 6_200 + (back * 911) % 5_400, "water": 1.8 + Double(back % 5) * 0.2,
                "sleepHours": 6.6 + Double(back % 4) * 0.4,
            ]
            if back % 3 == 0 { entry["weight"] = RecapMath.round1(66.8 + Double(back) * 0.012) }
            if back % 7 == 3 { entry["restDay"] = true }
            kept.append(entry)
        }
        return Self.json(kept)
    }
}
