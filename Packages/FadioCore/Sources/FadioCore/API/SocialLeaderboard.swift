import Foundation

// Le classement entre amis tel que le serveur le rend (lot Social) :
// `GET /gamification/leaderboard?metric=…&days=…` → `{ metric, days, entries: [{ rank, userId, username, displayName,
// avatarUrl, xp, level, streak, value, isSelf }] }`. La route est déclarée dans `GamificationEndpoints`.

/// Ce que le classement range (paramètre `metric`).
public enum SocialLeaderboardMetric: String, CaseIterable, Sendable {
    case sessions, steps, volume, streak, xp, level

    /// Compté sur une période (semaine ou mois) ; les autres sont des totaux ou une série en cours.
    public var hasPeriod: Bool {
        switch self {
        case .sessions, .steps, .volume: return true
        case .streak, .xp, .level: return false
        }
    }
}

/// La période du classement : les 7 ou 30 derniers jours.
public enum SocialLeaderboardPeriod: Int, CaseIterable, Sendable {
    case week = 7
    case month = 30
}

/// La réponse entière. `metric` dit ce que le serveur a vraiment rangé : un serveur qui ne connaît pas encore
/// la mesure demandée répond avec l'XP (ou sans `metric`), et ces valeurs ne doivent pas passer pour des séances.
public struct SocialLeaderboardResponse: Decodable, Equatable, Sendable {
    public var metric: String?
    public var rows: [SocialLeaderboardRow]

    public init(from decoder: Decoder) throws {
        rows = try LooseList<SocialLeaderboardRow>(from: decoder).items
        metric = (try? decoder.container(keyedBy: LooseKey.self))?.loose(String.self, "metric")
    }

    public func supports(_ asked: SocialLeaderboardMetric) -> Bool {
        !asked.hasPeriod || metric == asked.rawValue
    }
}

/// Une ligne du classement, avec toutes les valeurs que le serveur donne.
public struct SocialLeaderboardRow: Decodable, Equatable, Identifiable, Sendable {
    public var rank: Int?
    public var user: SocialUser?
    public var xp: Double?
    public var level: Int?
    /// La série de journal en cours (jours).
    public var streak: Int?
    /// Une valeur générique (anciennes formes `value` / `score`).
    public var value: Double?
    public var isMe: Bool

    public var id: String { user?.id ?? "rank-\(rank ?? -1)" }

    public init(rank: Int? = nil, user: SocialUser? = nil, xp: Double? = nil, level: Int? = nil, streak: Int? = nil,
                value: Double? = nil, isMe: Bool = false) {
        self.rank = rank
        self.user = user
        self.xp = xp
        self.level = level
        self.streak = streak
        self.value = value
        self.isMe = isMe
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        rank = c.looseInt("rank", "position")
        user = decodeUser(from: decoder, keys: ["user", "profile"])
        xp = c.looseDouble("xp", "xpTotal")
        level = c.looseInt("level")
        streak = c.looseInt("streak", "currentStreak")
        value = c.looseDouble("value", "score", "total")
        isMe = c.loose(Bool.self, "isSelf", "isMe", "me", "isCurrentUser") ?? false
    }

    /// La valeur rangée pour une mesure (la valeur générique sert de repli).
    public func score(for metric: SocialLeaderboardMetric) -> Double? {
        switch metric {
        case .sessions, .steps, .volume: return value
        case .xp: return xp ?? value
        case .streak: return streak.map { Double($0) } ?? value
        case .level: return level.map { Double($0) } ?? value
        }
    }
}
