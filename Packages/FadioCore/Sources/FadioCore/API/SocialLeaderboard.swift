import Foundation

// Le classement entre amis tel que le serveur le rend vraiment (lot Social) :
// `GET /gamification/leaderboard?metric=xp|streak|level` → `{ entries: [{ rank, userId, username, displayName,
// avatarUrl, xp, level, streak, isSelf }] }`. La route est déclarée dans `GamificationEndpoints`
// (`Endpoints.leaderboard(metric:days:)`) ; ce fichier n'ajoute que la lecture complète d'une ligne.

/// Ce que le classement range (paramètre `metric`).
public enum SocialLeaderboardMetric: String, CaseIterable, Sendable {
    case xp, streak, level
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
        case .xp: return xp ?? value
        case .streak: return streak.map { Double($0) } ?? value
        case .level: return level.map { Double($0) } ?? value
        }
    }
}
