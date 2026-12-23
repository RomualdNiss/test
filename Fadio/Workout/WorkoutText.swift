import SwiftUI
import FadioFeatures

/// Textes du domaine Séance composés à partir des valeurs (poids, répétitions, cibles, muscles).
enum WorkoutText {
    /// « 80 kg × 8 », « 8 reps » (poids du corps), « 80 kg », ou « — » quand rien n'est renseigné.
    static func setLine(_ set: LiveSet) -> String {
        setLine(weightKg: set.weightKg, reps: set.reps)
    }

    static func setLine(weightKg: Double?, reps: Int?) -> String {
        let weight = weightKg.flatMap { $0 > 0 ? Format.kg($0) : nil }
        let count = reps.flatMap { $0 > 0 ? $0 : nil }
        switch (weight, count) {
        case let (weight?, count?): return String(localized: "workout.set.line \(weight) \(String(count))")
        case let (weight?, nil): return weight
        case let (nil, count?): return String(localized: "workout.set.reps \(count)")
        case (nil, nil): return "—"
        }
    }

    /// Ce qu'on a fait dans une série : « 80 kg × 8 », « 5,20 km · 28:14 », « 1:00 ».
    static func performance(_ set: DoneSet) -> String {
        var parts: [String] = []
        if set.weightKg != nil || set.reps != nil { parts.append(setLine(weightKg: set.weightKg, reps: set.reps)) }
        if let distance = set.distanceKm { parts.append(SocialFormat.km(distance)) }
        if let duration = set.durationSec { parts.append(clock(duration)) }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    /// Ce qui l'accompagne, quand c'est renseigné : allure, cœur, calories, dénivelé, pente.
    static func performanceDetails(_ set: DoneSet) -> [String] {
        var parts: [String] = []
        if let pace = set.paceSecPerKm { parts.append(Self.pace(pace)) }
        if let avgHr = set.avgHr { parts.append(String(localized: "workout.done.avgHr \(Format.whole(avgHr))")) }
        if let maxHr = set.maxHr { parts.append(String(localized: "workout.done.maxHr \(Format.whole(maxHr))")) }
        if let calories = set.caloriesBurned { parts.append(SocialFormat.kcal(calories)) }
        if let climb = set.elevationGainM { parts.append(String(localized: "workout.done.elevation \(Format.whole(climb))")) }
        if let incline = set.inclinePct {
            parts.append(String(localized: "workout.done.incline \(incline.formatted(.number.precision(.fractionLength(0...1))))"))
        }
        return parts
    }

    /// « 5′26″ /km » ; à vélo (plus de 24 km/h) la vitesse parle mieux : « 28,4 km/h ».
    static func pace(_ secondsPerKm: Double) -> String {
        if secondsPerKm < 150 {
            let speed = 3_600 / secondsPerKm
            return String(localized: "workout.done.speed \(speed.formatted(.number.precision(.fractionLength(0...1))))")
        }
        return String(localized: "social.stat.pace.value \(SocialFormat.pace(secondsPerKm))")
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

    /// Le nom d'un groupe d'exercices enchaînés : superset (2), triset (3), circuit au-delà.
    static func groupName(memberCount: Int) -> String {
        switch memberCount {
        case ...2: return String(localized: "workout.superset")
        case 3: return String(localized: "workout.triset")
        default: return String(localized: "workout.circuit")
        }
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
        switch normalized(raw) {
        case "chest", "pectorals", "pecs", "upper_chest", "lower_chest", "serratus_anterior": return String(localized: "workout.muscle.chest")
        case "back", "lats", "latissimus_dorsi", "upper_back", "middle_back", "rhomboids", "teres_major": return String(localized: "workout.muscle.back")
        case "lower_back", "spine", "erector_spinae": return String(localized: "workout.muscle.lowerBack")
        case "shoulders", "delts", "deltoids", "front_delts", "rear_delts", "rear_deltoids", "rear_shoulders", "rotator_cuff": return String(localized: "workout.muscle.shoulders")
        case "biceps", "brachialis": return String(localized: "workout.muscle.biceps")
        case "triceps": return String(localized: "workout.muscle.triceps")
        case "forearms", "grip", "grip_muscles", "wrists", "wrist_flexors", "wrist_extensors", "hands": return String(localized: "workout.muscle.forearms")
        case "quads", "quadriceps": return String(localized: "workout.muscle.quads")
        case "hamstrings", "hams": return String(localized: "workout.muscle.hamstrings")
        case "glutes", "gluteus": return String(localized: "workout.muscle.glutes")
        case "calves", "soleus", "ankles", "ankle_stabilizers", "feet", "shins": return String(localized: "workout.muscle.calves")
        case "abs", "core", "abdominals", "lower_abs", "waist": return String(localized: "workout.muscle.core")
        case "obliques": return String(localized: "workout.muscle.obliques")
        case "traps", "trapezius", "levator_scapulae": return String(localized: "workout.muscle.traps")
        case "abductors": return String(localized: "workout.muscle.abductors")
        case "adductors", "inner_thighs", "groin": return String(localized: "workout.muscle.adductors")
        case "hips": return String(localized: "workout.muscle.hips")
        case "hip_flexors": return String(localized: "workout.muscle.hipFlexors")
        case "neck": return String(localized: "workout.muscle.neck")
        case "cardio", "cardiovascular_system": return String(localized: "workout.category.cardio")
        case "upper_legs": return String(localized: "workout.muscle.upperLegs")
        case "lower_legs": return String(localized: "workout.muscle.calves")
        case "upper_arms": return String(localized: "workout.muscle.arms")
        case "lower_arms": return String(localized: "workout.muscle.forearms")
        case "full_body", "fullbody": return String(localized: "workout.muscle.fullBody")
        case "legs": return String(localized: "workout.muscle.legs")
        case "arms": return String(localized: "workout.muscle.arms")
        default: return pretty(raw)
        }
    }

    static func equipment(_ raw: String) -> String {
        switch normalized(raw) {
        case "barbell": return String(localized: "workout.equipment.barbell")
        case "dumbbell", "dumbbells": return String(localized: "workout.equipment.dumbbell")
        case "machine", "leverage_machine", "lever": return String(localized: "workout.equipment.machine")
        case "cable", "pulley": return String(localized: "workout.equipment.cable")
        case "bodyweight", "body_weight", "none": return String(localized: "workout.equipment.bodyweight")
        case "kettlebell": return String(localized: "workout.equipment.kettlebell")
        case "band", "bands", "resistance_band": return String(localized: "workout.equipment.band")
        case "assisted": return String(localized: "workout.equipment.assisted")
        case "weighted": return String(localized: "workout.equipment.weighted")
        case "smith_machine", "smith": return String(localized: "workout.equipment.smith")
        case "ez_barbell", "ez_bar": return String(localized: "workout.equipment.ezBar")
        case "olympic_barbell": return String(localized: "workout.equipment.barbell")
        case "trap_bar": return String(localized: "workout.equipment.trapBar")
        case "sled_machine", "sled": return String(localized: "workout.equipment.sled")
        case "medicine_ball": return String(localized: "workout.equipment.medicineBall")
        case "stability_ball", "exercise_ball": return String(localized: "workout.equipment.stabilityBall")
        case "bosu_ball", "bosu": return String(localized: "workout.equipment.bosu")
        case "rope", "battling_ropes", "battle_ropes", "battle_rope": return String(localized: "workout.equipment.rope")
        case "roller", "foam_roller": return String(localized: "workout.equipment.roller")
        case "wheel_roller", "ab_wheel": return String(localized: "workout.equipment.abWheel")
        case "elliptical_machine", "elliptical", "cross_trainer": return String(localized: "workout.equipment.elliptical")
        case "stationary_bike": return String(localized: "workout.equipment.bike")
        case "stepmill_machine", "stepmill", "stair_machine": return String(localized: "workout.equipment.stepper")
        case "treadmill": return String(localized: "workout.equipment.treadmill")
        case "skierg_machine": return String(localized: "workout.equipment.skierg")
        case "upper_body_ergometer", "ergometer": return String(localized: "workout.equipment.ergometer")
        case "hammer": return String(localized: "workout.equipment.hammer")
        case "tire": return String(localized: "workout.equipment.tire")
        default: return pretty(raw)
        }
    }

    /// Le catalogue écrit « leverage machine », « leverage_machine » ou « Leverage-Machine » : une seule forme.
    private static func normalized(_ raw: String) -> String {
        raw.lowercased().trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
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

    /// L'initiale du jour (« L », « M »…) pour le programme de la semaine.
    static func weekdayInitial(_ day: DayKey) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else { return "" }
        var style = Date.FormatStyle.dateTime.weekday(.narrow)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// « 14 déc. » (axes de graphiques, frise des records).
    static func shortDay(_ day: DayKey) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else { return day.rawValue }
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// Une date de calendrier pour Swift Charts (midi UTC, pour ne jamais changer de jour).
    static func chartDate(_ day: DayKey) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
    }

    /// Un record : « 82,5 kg », « 12 répétitions ».
    static func record(_ record: PersonalRecord) -> String {
        if let weight = record.weightKg, let reps = record.reps { return setLine(weightKg: weight, reps: reps) }
        guard let value = record.value ?? record.estimatedOneRepMaxKg ?? record.weightKg else { return "—" }
        switch RecordKind(record.type) {
        case .reps:
            return String(localized: "workout.record.reps \(Int(value))")
        case .weight, .oneRepMax, .volume, .other:
            return record.unit == nil || record.unit == "kg" ? Format.kg(value) : Format.whole(value)
        }
    }

    /// Le genre d'un record (« Charge max », « 1RM estimé »…).
    static func recordKind(_ record: PersonalRecord) -> String {
        switch RecordKind(record.type) {
        case .weight: return String(localized: "workout.record.kind.weight")
        case .reps: return String(localized: "workout.record.kind.reps")
        case .oneRepMax: return String(localized: "workout.record.kind.e1rm")
        case .volume: return String(localized: "workout.record.kind.volume")
        case .other: return String(localized: "workout.record.generic")
        }
    }

    /// « 4 350 kg » ou « 4,3 t » au-delà de 10 tonnes.
    static func volume(_ kg: Double) -> String {
        if kg >= 10_000 {
            let tonnes = (kg / 100).rounded() / 10
            return String(localized: "workout.volume.tonnes \(tonnes.formatted(.number.precision(.fractionLength(0...1))))")
        }
        return Format.kg(kg)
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
