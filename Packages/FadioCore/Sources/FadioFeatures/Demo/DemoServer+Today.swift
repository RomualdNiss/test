import Foundation

// Réponses de démo du lot Today (refonte). Ce fichier appartient à ce lot seul.
// Elles remplacent la journée et les entrées communes par les mêmes chiffres, complétés de ce que
// la refonte d'Aujourd'hui montre en plus : récupération (VFC, FC au repos, qualité du sommeil).

extension DemoData {
    func todayResponses() -> [(String, String)] {
        [
            ("GET /days/\(today.rawValue)", todayDayJSON),
            ("GET /days/today", todayDayJSON),
            ("GET /entries", todayEntriesJSON),
        ]
    }

    /// Petit-déjeuner 420 kcal + déjeuner 690 kcal = 1 110 kcal ; objectif 2 100 → reste 990.
    /// Dépense 1 520 kcal = 1 169 (métabolisme et vie quotidienne) + 240 (activité) + 111 (digestion).
    private var todayDayJSON: String {
        Self.json([
            "date": today.rawValue, "hasEntry": true, "planLevel": "intermediate",
            "entry": [
                "id": 9_001, "date": today.rawValue, "kcalIn": 1_110, "kcalOut": 1_520, "balance": -410, "tef": 111,
                "p": 72, "c": 128, "f": 34, "steps": 5_400, "water": 1.2, "weight": 66.8,
                "sleepHours": 7.2, "sleepQuality": 4, "restingHr": 54, "hrv": 62, "notes": "",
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

    /// Les mêmes 9 semaines d'entrées que la base (poids en légère baisse), avec la récupération en plus.
    private var todayEntriesJSON: String {
        func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        var entries: [[String: Any]] = []
        for back in 0..<(9 * 7) {
            let day = today.adding(days: -back)
            let isToday = back == 0
            // Deux jours « absents » tels que la base les renvoie (0, pas null), pour que les captures montrent
            // « — » et jamais « 0 kg » ni « 0 pas » : avant-hier sans pesée, hier sans pas synchronisés.
            let missedWeighIn = back == 2, noSteps = back == 1
            let weight: Double? = isToday ? 66.8 : missedWeighIn ? 0
                : (back % 2 == 0) ? round1(66.8 + Double(back) * 0.028 + (back % 4 == 0 ? 0.1 : -0.05)) : nil
            let kcalIn: Double = isToday ? 1_110 : 1_950 + Double((back * 37) % 260)
            let kcalOut: Double = isToday ? 1_520 : 2_250 + Double((back * 53) % 300)
            let sleep = 6.8 + Double(back % 3) * 0.4
            var entry: [String: Any] = [
                "id": 9_001 - back, "date": day.rawValue,
                "kcalIn": kcalIn, "kcalOut": kcalOut,
                "balance": isToday ? -410 : kcalIn - kcalOut,
                "steps": isToday ? 5_400 : noSteps ? 0 : 6_500 + Double((back * 911) % 5_000),
                "water": isToday ? 1.2 : 2.0 + Double(back % 4) * 0.2,
                "sleepHours": sleep,
                "sleepQuality": sleep >= 7 ? 4 : 3,
                "restingHr": isToday ? 54 : 53 + Double(back % 4),
                "hrv": isToday ? 62 : 55 + Double((back * 7) % 11),
            ]
            if let weight { entry["weight"] = weight }
            entries.append(entry)
        }
        return Self.json(entries)
    }
}
