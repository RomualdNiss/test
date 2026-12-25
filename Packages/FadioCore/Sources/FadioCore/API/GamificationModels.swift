import Foundation

/// `GET /gamification/summary` : niveau, XP et séries en cours (forme tolérante).
public struct GamificationSummary: Decodable, Equatable, Sendable {
    public struct Streak: Decodable, Equatable, Sendable {
        /// `logging`, `workouts`, `hydration`… (texte brut).
        public var key: String
        public var current: Int?
        public var best: Int?
        /// Le dernier jour réussi (`YYYY-MM-DD`).
        public var lastSuccessDate: String?
        /// Quand le dernier jour manqué a été pardonné.
        public var graceUsedAt: String?

        init(key: String, current: Int?, best: Int?) {
            self.key = key
            self.current = current
            self.best = best
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            key = c.loose(String.self, "key", "streakType", "type", "kind", "name") ?? ""
            current = c.looseInt("current", "currentCount", "currentStreak", "count", "days")
            best = c.looseInt("best", "bestCount", "longest", "bestStreak", "longestStreak")
            lastSuccessDate = c.loose(String.self, "lastSuccessDate")
            graceUsedAt = c.loose(String.self, "graceUsedAt")
        }
    }

    /// Depuis le tout début, compté par le serveur.
    public struct Lifetime: Decodable, Equatable, Sendable {
        public var workoutsCompleted: Int?
        public var firstWorkoutDate: String?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            workoutsCompleted = c.looseInt("workoutsCompleted")
            firstWorkoutDate = c.loose(String.self, "firstWorkoutDate")
        }
    }

    /// `xp: { total, level, xpIntoLevel, xpForNextLevel, nextLevelXp }`, la forme du serveur.
    private struct ServerXP: Decodable {
        let total: Double?
        let level: Int?
        let intoLevel: Double?
        let nextLevelXp: Double?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            total = c.looseDouble("total")
            level = c.looseInt("level")
            intoLevel = c.looseDouble("xpIntoLevel")
            nextLevelXp = c.looseDouble("nextLevelXp")
        }
    }

    public var level: Int?
    public var xp: Double?
    /// XP total pour atteindre le niveau suivant, si le serveur le donne.
    public var nextLevelXp: Double?
    /// XP au début du niveau courant, si le serveur le donne.
    public var levelStartXp: Double?
    public var streaks: [Streak]
    public var lifetime: Lifetime?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        if let server = c.loose(ServerXP.self, "xp") {
            level = server.level
            xp = server.total
            nextLevelXp = server.nextLevelXp
            if let total = server.total, let into = server.intoLevel { levelStartXp = total - into }
        } else {
            level = c.looseInt("level", "currentLevel")
            xp = c.looseDouble("xp", "totalXp", "xpTotal")
            nextLevelXp = c.looseDouble("nextLevelXp", "xpForNextLevel", "nextLevelAt", "xpNextLevel")
            levelStartXp = c.looseDouble("levelStartXp", "currentLevelXp", "xpForCurrentLevel")
        }
        lifetime = c.loose(Lifetime.self, "lifetime")
        // Les séries : liste, ou dictionnaire `{ logging: { current, best } }`, ou `{ logging: 9 }`.
        if let list = c.loose([LossyElement<Streak>].self, "streaks") {
            streaks = list.compactMap(\.value)
        } else if let dict = c.loose([String: DictStreak].self, "streaks") {
            streaks = dict.keys.sorted().map { Streak(key: $0, current: dict[$0]?.current, best: dict[$0]?.best) }
        } else {
            streaks = []
        }
    }

    private struct DictStreak: Decodable {
        let current: Int?
        let best: Int?

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(Double.self) {
                current = Int(single.rounded())
                best = nil
                return
            }
            let c = try decoder.container(keyedBy: LooseKey.self)
            current = c.looseInt("current", "currentStreak", "count", "days")
            best = c.looseInt("best", "longest", "bestStreak", "longestStreak")
        }
    }

    /// Avancement dans le niveau (0…1) pour une jauge, seulement si le serveur donne les bornes.
    public var levelProgress: Double? {
        guard let xp, let next = nextLevelXp else { return nil }
        let start = levelStartXp ?? 0
        guard next > start else { return nil }
        return min(max((xp - start) / (next - start), 0), 1)
    }
}

/// Un badge du catalogue ou débloqué.
public struct Badge: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `workouts_100`, `workout_on_12_25`… : stable, contrairement à l'identifiant.
    public var key: String?
    public var name: String?
    public var description: String?
    public var icon: String?
    public var category: String?
    public var tier: String?
    public var unlockedAt: String?
    /// Avancement vers le badge (0…1), si le serveur le donne.
    public var progress: Double?
    /// Ce que le badge mesure (`workouts_completed`…) et le palier à atteindre.
    public var metric: String?
    public var ruleValue: Double?
    public var xpReward: Double?
    /// Un badge mystère : l'app cache son nom et sa condition tant qu'il n'est pas gagné.
    public var isSecret: Bool

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        // Mes badges arrivent emballés : `{ id, earnedAt, context, badge: { …catalogue } }`.
        if var nested = c.loose(Badge.self, "badge") {
            nested.unlockedAt = c.loose(String.self, "earnedAt", "unlockedAt", "awardedAt") ?? nested.unlockedAt
            self = nested
            return
        }
        guard let id = c.looseID("id", "key", "badgeKey", "code") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Badge sans id"))
        }
        self.id = id.rawValue
        name = c.loose(String.self, "name", "title", "label")
        description = c.loose(String.self, "description", "details")
        icon = c.loose(String.self, "icon", "emoji", "iconUrl")
        category = c.loose(String.self, "category", "group")
        tier = c.loose(String.self, "tier", "rarity", "level")
        unlockedAt = c.loose(String.self, "unlockedAt", "earnedAt", "awardedAt")
        progress = c.looseDouble("progress")
        key = c.loose(String.self, "key", "badgeKey")
        metric = c.loose(String.self, "metric").flatMap { $0.isEmpty ? nil : $0 }
        ruleValue = c.looseDouble("ruleValue").flatMap { $0 > 0 ? $0 : nil }
        xpReward = c.looseDouble("xpReward")
        isSecret = c.loose(Bool.self, "secret") ?? false
    }

    public var isUnlocked: Bool { unlockedAt != nil }
}

/// Un déblocage récent, à célébrer : un badge, un niveau passé ou un objectif atteint.
public struct BadgeUnlock: Decodable, Equatable, Identifiable, Sendable {
    public enum Content: Equatable, Sendable {
        case badge(name: String?)
        case levelUp(level: Int?)
        case objective(title: String?)
    }

    public var id: String
    /// Le niveau atteint (`kind` = `level_up`).
    public var level: Int?
    /// Le titre de l'objectif atteint (`kind` = `objective`).
    public var title: String?
    public var badge: Badge?
    public var badgeKey: String?
    /// `badge`, `level`… (texte brut).
    public var kind: String?
    public var unlockedAt: String?
    public var xp: Double?
    /// Ce que mesurait l'objectif atteint, et sa cible (absents des anciens déblocages).
    public var metric: String?
    public var target: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        badge = c.loose(Badge.self, "badge")
        badgeKey = c.looseID("badgeKey", "key", "badgeId")?.rawValue ?? badge?.id
        guard let id = c.looseID("id")?.rawValue ?? badgeKey else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Déblocage sans id"))
        }
        self.id = id
        kind = c.loose(String.self, "kind", "type")
        level = c.looseInt("level")
        title = c.loose(String.self, "title")
        unlockedAt = c.loose(String.self, "unlockedAt", "at", "createdAt", "earnedAt")
        xp = c.looseDouble("xp", "xpAwarded")
        metric = c.loose(String.self, "metric")
        target = c.looseDouble("target")
    }

    public var content: Content {
        let kind = (kind ?? "").lowercased()
        if badge == nil, kind.contains("level") { return .levelUp(level: level.flatMap { $0 > 0 ? $0 : nil }) }
        if badge == nil, kind.contains("objective") {
            return .objective(title: title.map(ObjectiveTitle.name).flatMap { $0.isEmpty ? nil : $0 })
        }
        return .badge(name: badge?.name ?? title)
    }
}

/// Le serveur écrit « Objectif accompli: Faire 3 séances » : l'app le dit déjà à côté, seul le nom compte.
public enum ObjectiveTitle {
    public static func name(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["objectif accompli", "objective complete", "objective completed"] {
            guard let range = trimmed.range(of: prefix, options: [.caseInsensitive, .anchored]) else { continue }
            let rest = trimmed[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard rest.hasPrefix(":") else { continue }
            return String(rest.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }
}

/// Les métriques d'un objectif de performance (liste de la doc).
public enum ObjectiveMetric: String, Codable, CaseIterable, Sendable {
    case logDaysInPeriod = "log_days_in_period"
    case hydrationDaysInPeriod = "hydration_days_in_period"
    case stepsDaysInPeriod = "steps_days_in_period"
    case macroDaysInPeriod = "macro_days_in_period"
    case workoutsInPeriod = "workouts_in_period"
    case mealsInPeriod = "meals_in_period"
    case prInPeriod = "pr_in_period"
    case volumeInPeriod = "volume_in_period"
    case distanceInPeriod = "distance_in_period"
    case durationInPeriod = "duration_in_period"
    case e1rmBestInPeriod = "e1rm_best_in_period"

    /// Vrai si la métrique vise un exercice : `metricRef` (l'identifiant de l'exercice) est alors exigé.
    public var requiresReference: Bool {
        self == .e1rmBestInPeriod
    }
}

/// Vrai si la métrique (même inconnue, en texte brut) exige `metricRef`.
public func metricRequiresReference(_ metric: String) -> Bool {
    ObjectiveMetric(rawValue: metric)?.requiresReference ?? false
}

public enum ObjectivePeriod: String, Codable, CaseIterable, Sendable {
    case weekly, monthly
}

/// Un objectif de performance (« 100 kg au développé couché ce mois-ci »).
public struct PerformanceObjective: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String?
    public var metric: String?
    public var target: Double?
    /// La valeur atteinte sur la période en cours, si le serveur la donne.
    public var current: Double?
    public var metricRef: String?
    public var period: String?
    public var periodStart: String?
    public var periodEnd: String?
    public var completedAt: String?
    public var createdAt: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "objectiveId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Objectif sans id"))
        }
        self.id = id.rawValue
        title = c.loose(String.self, "title", "name")
        metric = c.loose(String.self, "metric")
        target = c.looseDouble("target", "targetValue")
        current = c.looseDouble("current", "progress", "value", "currentValue")
        metricRef = c.looseID("metricRef")?.rawValue
        period = c.loose(String.self, "period")
        periodStart = c.loose(String.self, "periodStart")
        periodEnd = c.loose(String.self, "periodEnd")
        completedAt = c.loose(String.self, "completedAt", "achievedAt")
        createdAt = c.loose(String.self, "createdAt")
    }

    public var metricValue: ObjectiveMetric? { metric.flatMap(ObjectiveMetric.init(rawValue:)) }
    public var periodValue: ObjectivePeriod? { period.flatMap(ObjectivePeriod.init(rawValue:)) }
    public var isCompleted: Bool {
        if completedAt != nil { return true }
        if let current, let target, target > 0 { return current >= target }
        return false
    }
}

public struct CreateObjectiveBody: Encodable, Equatable, Sendable {
    public var title: String
    public var metric: ObjectiveMetric
    public var target: Double
    public var metricRef: String?
    public var period: ObjectivePeriod

    public init(title: String, metric: ObjectiveMetric, target: Double, metricRef: String? = nil, period: ObjectivePeriod = .weekly) {
        self.title = title
        self.metric = metric
        self.target = target
        self.metricRef = metricRef
        self.period = period
    }

    /// L'objectif est-il envoyable ? (cible positive, exercice fourni quand il est exigé)
    public var isValid: Bool {
        guard target > 0, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if metric.requiresReference {
            return !(metricRef ?? "").isEmpty
        }
        return true
    }
}
