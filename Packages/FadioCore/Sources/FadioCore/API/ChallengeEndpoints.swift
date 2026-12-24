import Foundation

// Les défis entre amis côté serveur : `/social/challenges`.

/// Un participant : `status` vaut `joined` ou `invited` ; `value` n'existe que s'il a rejoint.
public struct ChallengeMemberRecord: Decodable, Equatable, Sendable {
    public var user: SocialUser
    public var isMe: Bool
    public var status: String
    public var value: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let user = c.loose(SocialUser.self, "user") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Participant sans compte"))
        }
        self.user = user
        isMe = c.loose(Bool.self, "isMe") ?? false
        status = c.loose(String.self, "status") ?? "invited"
        value = c.looseDouble("value")
    }
}

public struct ChallengeRecord: Decodable, Equatable, Sendable {
    public var id: String
    public var metric: String
    public var period: String
    public var target: Double
    public var start: DayKey
    public var end: DayKey
    public var ownerId: String?
    public var isOwner: Bool
    public var myStatus: String
    public var participants: [ChallengeMemberRecord]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id"), let metric = c.loose(String.self, "metric"), let period = c.loose(String.self, "period"),
              let target = c.looseDouble("target"),
              let start = c.loose(String.self, "start").flatMap({ DayKey($0) }),
              let end = c.loose(String.self, "end").flatMap({ DayKey($0) }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Défi incomplet"))
        }
        self.id = id.rawValue
        self.metric = metric
        self.period = period
        self.target = target
        self.start = start
        self.end = end
        ownerId = c.looseID("ownerId")?.rawValue
        isOwner = c.loose(Bool.self, "isOwner") ?? false
        myStatus = c.loose(String.self, "myStatus") ?? "joined"
        participants = (c.loose([LossyElement<ChallengeMemberRecord>].self, "participants") ?? []).compactMap(\.value)
    }
}

/// Mes défis. `isConfigured` faux : le serveur ne sait pas encore les garder.
public struct ChallengeListResponse: Decodable, Equatable, Sendable {
    public var isConfigured: Bool
    public var challenges: [ChallengeRecord]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        isConfigured = c.loose(Bool.self, "configured") ?? false
        challenges = (c.loose([LossyElement<ChallengeRecord>].self, "challenges") ?? []).compactMap(\.value)
    }
}

/// Un défi à créer. La fin est calculée par le serveur.
public struct ChallengeInput: Encodable, Sendable {
    public var id: String
    public var metric: String
    public var period: String
    public var target: Double
    public var start: String
    public var friendIds: [String]

    public init(id: String, metric: String, period: String, target: Double, start: String, friendIds: [String]) {
        self.id = id
        self.metric = metric
        self.period = period
        self.target = target
        self.start = start
        self.friendIds = friendIds
    }
}

public extension Endpoints {
    static func challenges() -> APIRequest { .get("/social/challenges") }

    /// Rejouable : l'identifiant vient de l'app.
    static func createChallenge(_ input: ChallengeInput) throws -> APIRequest {
        try .write(.post, "/social/challenges", json: input)
    }

    /// Refuser sert aussi à quitter un défi rejoint.
    static func answerChallenge(id: String, accept: Bool) -> APIRequest {
        .write(.post, "/social/challenges/\(id)/\(accept ? "accept" : "decline")")
    }

    static func deleteChallenge(id: String) -> APIRequest {
        .write(.delete, "/social/challenges/\(id)")
    }
}
