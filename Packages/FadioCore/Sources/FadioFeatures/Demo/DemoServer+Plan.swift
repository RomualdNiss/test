import Foundation

extension DemoData {
    /// L'aperçu du plan de Camille : les mêmes lignes que le vrai calcul, pour le cap et le rythme demandés.
    func goalPlanPreviewJSON(_ body: Data?) -> String {
        let draft = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let goal = draft["goalType"] as? String ?? "lose"
        let pace = draft["pace"] as? [String: Any]
        let weekly = goal == "maintain" ? 0 : (pace?["weeklyKg"] as? NSNumber)?.doubleValue ?? 0.3
        let target = (draft["targetWeightKg"] as? NSNumber)?.doubleValue ?? 63
        let stepGoal = (draft["stepGoal"] as? NSNumber)?.doubleValue ?? 8_000
        let steps = (stepGoal * 0.0268).rounded()
        let spent = 1_392 + 209 + steps + 107 + 180
        let manual = draft["calorieMode"] as? String == "manual" ? (draft["manualKcalIn"] as? NSNumber)?.doubleValue : nil
        let intake = manual ?? (spent + (goal == "gain" ? 1 : -1) * (weekly * 1_100).rounded())
        let fat = (max(intake * 0.27 / 9, 53)).rounded()
        let protein: Double = 107
        let settings: [String: Any] = ["kcalInGoal": intake, "proteinGoal": protein, "fatGoal": fat,
                                       "carbsGoal": ((intake - protein * 4 - fat * 9) / 4).rounded()]
        let energy: [String: Any] = ["bmr": 1_392, "dailyMovement": 209, "jobKcal": 0, "gesturesKcal": 209, "stepGoal": stepGoal,
                                     "stepsKcal": steps, "sessionsPerWeek": 3, "kcalPerSession": 250, "sessionsKcal": 107,
                                     "activeKcal": steps + 107, "tef": 180, "tdee": spent]
        var plan: [String: Any] = ["kcalInGoal": intake, "tdee": spent, "bmr": 1_392, "tef": 180, "energy": energy,
                                   "effectiveWeeklyKg": weekly, "minManualKcalIn": 1_253, "warnings": [String](), "settingsPatch": settings]
        if weekly > 0 {
            let days = Int((abs(66.8 - target) / weekly * 7).rounded(.up))
            plan["effectiveTargetDate"] = today.adding(days: days).rawValue
        }
        return Self.json(["canSave": true, "issues": [String: Any](), "plan": plan,
                                "pace": ["weeklyKg": weekly, "errors": [String](), "warnings": [String]()] as [String: Any]])
    }
}
