import Foundation

/// Le dessin d'un badge : un signe qui dit ce qu'on a fait (un calendrier « 7 » pour la semaine parfaite,
/// un cadeau pour Noël…), une couleur par domaine, et le chiffre du palier quand il compte.
/// Le serveur donne la métrique et le palier ; à défaut (notification, ancien serveur), la clé suffit.
public struct BadgeArt: Equatable, Sendable {
    public enum Glyph: Equatable, Sendable {
        /// Un SF Symbol.
        case symbol(String)
        /// Une page de calendrier avec ce chiffre.
        case calendar(String)
    }

    /// Une couleur par domaine (la vue choisit la teinte).
    public enum Tint: Equatable, Sendable {
        case effort, water, amber, violet
    }

    public var glyph: Glyph
    /// Le palier, sous le signe (« 50 », « 100 »…).
    public var number: String?
    public var tint: Tint

    public init(glyph: Glyph, number: String? = nil, tint: Tint) {
        self.glyph = glyph
        self.number = number
        self.tint = tint
    }

    public static let level = BadgeArt(glyph: .symbol("star.fill"), tint: .amber)
    public static let mystery = BadgeArt(glyph: .symbol("questionmark"), tint: .violet)
    static let fallback = BadgeArt(glyph: .symbol("rosette"), tint: .amber)
    static let objectiveFallback = BadgeArt(glyph: .symbol("target"), tint: .violet)

    // MARK: Depuis un badge

    public init(badge: Badge) {
        self = Self.make(key: badge.key, metric: badge.metric, value: badge.ruleValue)
    }

    public static func make(key: String?, metric: String? = nil, value: Double? = nil) -> BadgeArt {
        let key = (key ?? "").lowercased()
        if let metric, let art = drawing(metric: metric, value: value ?? trailingNumber(key)) { return art }
        if let art = drawing(metric: key, value: value) { return art }
        for (prefix, metric) in keyPrefixes where key.hasPrefix(prefix) {
            return drawing(metric: metric, value: value ?? trailingNumber(key)) ?? fallback
        }
        return fallback
    }

    /// Les clés qui ne portent pas le nom de leur métrique (premiers badges du serveur).
    private static let keyPrefixes: [(String, String)] = [
        ("first_log", "days_logged"), ("days_logged", "days_logged"), ("log_", "logging_streak"), ("streak_", "logging_streak"),
        ("hydration", "hydration_streak"), ("steps_day", "max_steps_day"), ("steps_total", "total_steps"), ("steps", "steps_streak"),
        ("first_workout", "workouts_completed"), ("workouts_", "workouts_completed"), ("workout_streak", "workout_streak"),
        ("first_pr", "pr_count"), ("pr_", "pr_count"), ("volume", "total_volume_kg"),
        ("first_meal", "meals_logged"), ("meals", "meals_logged"), ("first_scan", "barcode_scans"), ("scans", "barcode_scans"),
        ("nutrition_streak", "nutrition_streak"), ("distinct_foods", "distinct_foods"),
        ("first_weigh", "weight_logs"), ("weight_logs", "weight_logs"), ("weight_streak", "weight_streak"), ("weight_goal", "weight_goal_reached"),
        ("first_friend", "friends_count"), ("friends", "friends_count"), ("level", "level"), ("secret_centurion", "level"),
        ("secret_triple", "active_streaks_7"),
        ("perfect_weeks", "perfect_weeks"), ("regular_weeks", "regular_weeks"), ("early_workouts", "early_workouts"),
        ("late_workouts", "late_workouts"), ("weekend_doubles", "weekend_doubles"), ("monday_workouts", "monday_workouts"),
        ("workout_weekdays", "workout_weekdays"), ("workout_months", "workout_months"),
    ]

    // MARK: Depuis un objectif

    /// Un objectif atteint. Les anciens déblocages n'ont que leur titre : on le lit.
    public static func objective(title: String?, metric: String? = nil, target: Double? = nil) -> BadgeArt {
        if let metric, let art = drawing(metric: metric, value: target) { return art }
        let words = (title ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
        if let known = objectiveTitles[words] { return drawing(metric: known.0, value: known.1) ?? objectiveFallback }
        let list = words.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        func has(_ prefixes: String...) -> Bool { list.contains { word in prefixes.contains { word.hasPrefix($0) } } }
        let number = list.compactMap { Int($0) }.first.map(Double.init)
        let metricFromTitle: String
        if has("record") || list.contains("pr") { metricFromTitle = "pr_in_period" }
        else if has("seance", "workout", "entrainement") { metricFromTitle = "workouts_in_period" }
        else if has("hydrat", "eau", "water") { metricFromTitle = "hydration_days_in_period" }
        else if has("macro") { metricFromTitle = "macro_days_in_period" }
        else if has("repas", "meal") { metricFromTitle = "meals_in_period" }
        else if has("km", "course", "courir") { metricFromTitle = "distance_in_period" }
        else if list.contains("pas") || has("step", "march") { return drawing(metric: "steps_days_in_period", value: nil) ?? objectiveFallback }
        else { return objectiveFallback }
        return drawing(metric: metricFromTitle, value: number) ?? objectiveFallback
    }

    /// Les défis automatiques du serveur dont le titre ne dit pas la mesure (sans accents ni majuscules).
    private static let objectiveTitles: [String: (String, Double)] = [
        "semaine parfaite": ("log_days_in_period", 7), "assiduite mensuelle": ("log_days_in_period", 25),
        "marcheur assidu": ("steps_days_in_period", 5), "macros au top": ("macro_days_in_period", 6),
        "un nouveau record": ("pr_in_period", 1), "chasseur de records": ("pr_in_period", 4),
        "grosse charge": ("volume_in_period", 50_000), "carnet nutrition": ("meals_in_period", 20),
        "hydratation mensuelle": ("hydration_days_in_period", 20),
    ]

    // MARK: Métrique → dessin

    /// Les signes simples : métrique → symbole et couleur. Le palier s'écrit dessous à partir de 2.
    static let symbols: [String: (symbol: String, tint: Tint)] = [
        "logging_streak": ("flame.fill", .amber), "workout_streak": ("flame.fill", .effort),
        "hydration_streak": ("drop.fill", .water), "hydration_days_in_period": ("drop.fill", .water),
        "steps_streak": ("figure.walk", .water), "steps_days_in_period": ("figure.walk", .water),
        "max_steps_day": ("shoeprints.fill", .water), "total_steps": ("shoeprints.fill", .water),
        "workouts_completed": ("dumbbell.fill", .effort), "workouts_in_period": ("dumbbell.fill", .effort),
        "pr_count": ("trophy.fill", .amber), "pr_in_period": ("trophy.fill", .amber), "e1rm_best_in_period": ("trophy.fill", .amber),
        "total_volume_kg": ("figure.strengthtraining.traditional", .effort), "volume_in_period": ("figure.strengthtraining.traditional", .effort),
        "distance_in_period": ("figure.run", .effort), "duration_in_period": ("stopwatch.fill", .effort),
        "meals_logged": ("fork.knife", .amber), "meals_in_period": ("fork.knife", .amber),
        "barcode_scans": ("barcode.viewfinder", .violet), "distinct_foods": ("carrot.fill", .amber),
        "nutrition_streak": ("chart.pie.fill", .violet), "macro_days_in_period": ("chart.pie.fill", .violet),
        "weight_logs": ("scalemass.fill", .violet), "weight_streak": ("scalemass.fill", .violet), "weight_goal_reached": ("target", .violet),
        "friends_count": ("person.2.fill", .violet), "level": ("star.fill", .amber),
        "active_streaks_7": ("bolt.fill", .amber), "comeback": ("arrow.counterclockwise", .violet),
        "regular_weeks": ("metronome.fill", .effort), "early_workouts": ("sunrise.fill", .amber), "late_workouts": ("moon.stars.fill", .violet),
        "weekend_doubles": ("beach.umbrella.fill", .effort), "monday_workouts": ("cup.and.saucer.fill", .effort),
        "max_workouts_day": ("repeat", .effort), "workout_returns": ("arrow.uturn.up", .violet), "birthday_workouts": ("birthday.cake.fill", .effort),
        "workout_on_01_01": ("party.popper.fill", .amber), "workout_on_02_14": ("heart.fill", .effort),
        "workout_on_04_01": ("fish.fill", .water), "workout_on_05_01": ("hammer.fill", .violet),
        "workout_on_06_21": ("sun.max.fill", .amber), "workout_on_07_14": ("fireworks", .violet),
        "workout_on_10_31": ("moon.haze.fill", .violet), "workout_on_12_24": ("snowflake", .water),
        "workout_on_12_25": ("gift.fill", .effort), "workout_on_12_31": ("fireworks", .amber),
    ]

    /// Tous les symboles employés : un test vérifie qu'iOS les connaît.
    public static var allSymbols: Set<String> {
        Set(symbols.values.map(\.symbol)).union(["star.fill", "questionmark", "rosette", "target", "sparkles"])
    }

    private static func drawing(metric: String, value: Double?) -> BadgeArt? {
        switch metric {
        case "days_logged":
            // Le tout premier jour est un début, pas un total.
            guard let value, value > 1 else { return BadgeArt(glyph: .symbol("sparkles"), tint: .amber) }
            return BadgeArt(glyph: .calendar(short(value)), tint: .amber)
        case "log_days_in_period":
            return BadgeArt(glyph: .calendar(value.map(short) ?? "7"), tint: .amber)
        case "perfect_weeks":
            return BadgeArt(glyph: .calendar("7"), number: value.flatMap { $0 > 1 ? "× " + short($0) : nil }, tint: .amber)
        case "workout_weekdays": return BadgeArt(glyph: .calendar("7"), tint: .effort)
        case "workout_months": return BadgeArt(glyph: .calendar("12"), tint: .effort)
        case "friday13_workouts": return BadgeArt(glyph: .calendar("13"), tint: .violet)
        default: break
        }
        if let known = symbols[metric] {
            let isOnce = metric == "active_streaks_7" || metric == "weight_goal_reached"
            let isVolume = metric == "total_volume_kg" || metric == "volume_in_period"
            var number: String?
            if let value, value > 1, !isOnce {
                number = isVolume ? short(value / 1_000) + " t" : short(value)
            }
            return BadgeArt(glyph: .symbol(known.symbol), number: number, tint: known.tint)
        }
        // Une date que l'app ne connaît pas encore : la page de calendrier de ce jour.
        let parts = metric.split(separator: "_")
        if metric.hasPrefix("workout_on_"), parts.count == 4, let day = Int(parts[3]) {
            return BadgeArt(glyph: .calendar(String(day)), tint: .effort)
        }
        return nil
    }

    /// « 50 », « 20k », « 1M » : court, pour tenir sous le signe.
    static func short(_ value: Double) -> String {
        func text(_ number: Double, _ suffix: String) -> String {
            number == number.rounded() ? "\(Int(number))\(suffix)" : "\((number * 10).rounded() / 10)\(suffix)"
        }
        guard value.isFinite, value < 1_000_000_000 else { return "" }
        if value >= 1_000_000 { return text(value / 1_000_000, "M") }
        if value >= 10_000 { return text(value / 1_000, "k") }
        return text(value, "")
    }

    /// Le palier écrit dans la clé : `workouts_100` → 100, `steps_day_20k` → 20 000, `volume_10t` → 10 000.
    static func trailingNumber(_ key: String) -> Double? {
        guard let part = key.split(separator: "_").last(where: { $0.first?.isNumber == true }) else { return nil }
        let digits = part.prefix { $0.isNumber }
        guard let number = Double(digits) else { return nil }
        switch part.dropFirst(digits.count) {
        case "k", "t": return number * 1_000
        case "m": return number * 1_000_000
        default: return number
        }
    }
}

/// La rareté d'un badge, donnée par le serveur : la couleur de son contour.
public enum BadgeTier: String, CaseIterable, Sendable {
    case bronze, silver, gold, platinum, legendary

    public init?(_ raw: String?) {
        guard let tier = raw.flatMap({ BadgeTier(rawValue: $0.lowercased()) }) else { return nil }
        self = tier
    }
}

extension Badge {
    public var art: BadgeArt { BadgeArt(badge: self) }
    public var tierValue: BadgeTier? { BadgeTier(tier) }
    /// Caché tant qu'il n'est pas gagné : ni nom, ni condition.
    public var isMystery: Bool { isSecret && !isUnlocked }
    /// Un badge qui tombe un jour précis de l'année (ou de ta vie) : l'indice d'un badge mystère.
    public var isAboutADay: Bool {
        let measured = metric ?? key ?? ""
        return measured.hasPrefix("workout_on_") || measured == "friday13_workouts" || measured == "birthday_workouts"
    }
}

extension BadgeUnlock {
    public var art: BadgeArt {
        switch content {
        case .badge: return badge.map(BadgeArt.init(badge:)) ?? BadgeArt.make(key: badgeKey)
        case .levelUp(let level):
            var art = BadgeArt.level
            art.number = level.map(String.init)
            return art
        case .objective(let title): return BadgeArt.objective(title: title, metric: metric, target: target)
        }
    }

    public var tierValue: BadgeTier? { badge?.tierValue }
}
