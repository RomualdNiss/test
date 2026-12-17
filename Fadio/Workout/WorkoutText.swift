import SwiftUI
import FadioFeatures

/// Textes du domaine Séance composés à partir des valeurs (poids, répétitions, cibles, muscles).
enum WorkoutText {
    /// « 80 kg × 8 », « — × 8 », « 80 kg × — ».
    static func setLine(_ set: LiveSet) -> String {
        setLine(weightKg: set.weightKg, reps: set.reps)
    }

    static func setLine(weightKg: Double?, reps: Int?) -> String {
        let weight = weightKg.map(Format.kg) ?? "—"
        let count = reps.map { String($0) } ?? "—"
        return String(localized: "workout.set.line \(weight) \(count)")
    }

    /// « 3 × 6–10 », « 4 × 8 », « 3 × 12+ », « 6–10 reps ».
    static func target(_ target: SetTarget) -> String? {
        let reps: String?
        switch target.reps {
        case .none: reps = nil
        case .exact(let n): reps = String(n)
        case .range(let low, let high): reps = "\(low)–\(high)"
        case .atLeast(let n): reps = "\(n)+"
        case .atMost(let n): reps = "≤ \(n)"
        }
        switch (target.sets, reps) {
        case let (sets?, reps?): return String(localized: "workout.target.setsReps \(sets) \(reps)")
        case let (sets?, nil): return String(localized: "workout.target.sets \(sets)")
        case let (nil, reps?): return String(localized: "workout.target.reps \(reps)")
        case (nil, nil): return nil
        }
    }

    /// Durée « 1:47 » ou « 1:02:10 ».
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Durée longue lisible (« 52 min »), pour le bilan et VoiceOver.
    static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func setType(_ type: WorkoutSetType) -> String {
        switch type {
        case .normal: return String(localized: "workout.setType.normal")
        case .warmup: return String(localized: "workout.setType.warmup")
        case .drop: return String(localized: "workout.setType.drop")
        case .failure: return String(localized: "workout.setType.failure")
        case .amrap: return String(localized: "workout.setType.amrap")
        }
    }

    static func category(_ category: ExerciseCategory) -> String {
        switch category {
        case .strength: return String(localized: "workout.category.strength")
        case .cardio: return String(localized: "workout.category.cardio")
        case .mobility: return String(localized: "workout.category.mobility")
        case .sport: return String(localized: "workout.category.sport")
        case .other: return String(localized: "workout.category.other")
        }
    }

    /// Nom d'un muscle de l'API ; une valeur inconnue est montrée telle quelle, joliment.
    static func muscle(_ raw: String) -> String {
        switch raw.lowercased() {
        case "chest", "pectorals": return String(localized: "workout.muscle.chest")
        case "back", "lats", "upper_back": return String(localized: "workout.muscle.back")
        case "shoulders", "delts": return String(localized: "workout.muscle.shoulders")
        case "biceps": return String(localized: "workout.muscle.biceps")
        case "triceps": return String(localized: "workout.muscle.triceps")
        case "forearms": return String(localized: "workout.muscle.forearms")
        case "quads", "quadriceps": return String(localized: "workout.muscle.quads")
        case "hamstrings": return String(localized: "workout.muscle.hamstrings")
        case "glutes": return String(localized: "workout.muscle.glutes")
        case "calves": return String(localized: "workout.muscle.calves")
        case "abs", "core", "abdominals": return String(localized: "workout.muscle.core")
        case "traps", "trapezius": return String(localized: "workout.muscle.traps")
        case "full_body", "fullbody": return String(localized: "workout.muscle.fullBody")
        case "legs": return String(localized: "workout.muscle.legs")
        default: return pretty(raw)
        }
    }

    static func equipment(_ raw: String) -> String {
        switch raw.lowercased() {
        case "barbell": return String(localized: "workout.equipment.barbell")
        case "dumbbell", "dumbbells": return String(localized: "workout.equipment.dumbbell")
        case "machine": return String(localized: "workout.equipment.machine")
        case "cable": return String(localized: "workout.equipment.cable")
        case "bodyweight", "none": return String(localized: "workout.equipment.bodyweight")
        case "kettlebell": return String(localized: "workout.equipment.kettlebell")
        case "band", "bands": return String(localized: "workout.equipment.band")
        default: return pretty(raw)
        }
    }

    private static func pretty(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// La date d'un jour, dans la langue de l'iPhone (« lun. 14 déc. »).
    static func day(_ day: DayKey) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else { return day.rawValue }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// « décembre 2026 » à partir de « 2026-12 ».
    static func month(_ key: String) -> String {
        guard let day = DayKey(key + "-01") else { return key }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: 1)) else { return key }
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.timeZone = calendar.timeZone
        return date.formatted(style).capitalized
    }
}
