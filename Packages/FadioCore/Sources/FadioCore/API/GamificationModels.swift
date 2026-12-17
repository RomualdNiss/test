import Foundation

/// `GET /gamification/summary` : niveau, XP et séries en cours (forme tolérante).
public struct GamificationSummary: Decodable, Equatable, Sendable {
    public struct Streak: Decodable, Equatable, Sendable {
        /// `logging`, `workouts`, `hydration`… (texte brut).
        public var key: String
        public var current: Int?
        public var best: Int?

        init(key: String, current: Int?, best: Int?) {
            self.key = key
            self.current = current
            self.best = best
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            key = c.loose(String.self, "key", "type", "kind", "name") ?? ""
            current = c.looseInt("current", "currentStreak", "count", "days")
            best = c.looseInt("best", "longest", "bestStreak", "longestStreak")
        }
    }

    public var level: Int?
    public var xp: Double?
    /// XP total pour atteindre le niveau suivant, si le serveur le donne.
    public var nextLevelXp: Double?
    /// XP au début du niveau courant, si le serveur le donne.
    public var levelStartXp: Double?
    public var streaks: [Streak]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        level = c.looseInt("level", "currentLevel")
        xp = c.looseDouble("xp", "totalXp", "xpTotal")
        nextLevelXp = c.looseDouble("nextLevelXp", "xpForNextLevel", "nextLevelAt", "xpNextLevel")
        levelStartXp = c.looseDouble("levelStartXp", "currentLevelXp", "xpForCurrentLevel")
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
    public var name: String?
    public var description: String?
    public var icon: String?
    public var category: String?
    public var tier: String?
    public var unlockedAt: String?
    /// Avancement vers le badge (0…1), si le serveur le donne.
    public var progress: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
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
    }

    public var isUnlocked: Bool { unlockedAt != nil }
}

/// Un déblocage récent, à célébrer.
public struct BadgeUnlock: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var badge: Badge?
    public var badgeKey: String?
    /// `badge`, `level`… (texte brut).
    public var kind: String?
    public var unlockedAt: String?
    public var xp: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        badge = c.loose(Badge.self, "badge")
        badgeKey = c.looseID("badgeKey", "key", "badgeId")?.rawValue ?? badge?.id
        guard let id = c.looseID("id")?.rawValue ?? badgeKey else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Déblocage sans id"))
        }
        self.id = id
        kind = c.loose(String.self, "kind", "type")
        unlockedAt = c.loose(String.self, "unlockedAt", "createdAt", "earnedAt")
        xp = c.looseDouble("xp", "xpAwarded")
    }
}

/// Une ligne du classement entre amis.
public struct LeaderboardEntry: Decodable, Equatable, Identifiable, Sendable {
    public var rank: Int?
    public var user: SocialUser?
    public var value: Double?
    public var isMe: Bool

    public var id: String { user?.id ?? "rank-\(rank ?? -1)" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        rank = c.looseInt("rank", "position")
        user = decodeUser(from: decoder, keys: ["user", "profile"])
        value = c.looseDouble("value", "score", "total")
        isMe = c.loose(Bool.self, "isMe", "me", "isCurrentUser") ?? false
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
