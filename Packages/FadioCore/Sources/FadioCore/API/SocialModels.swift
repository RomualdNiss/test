import Foundation

// MARK: Valeurs

/// Qui voit une publication ou un profil.
public enum SocialVisibility: String, Codable, CaseIterable, Sendable {
    case friends
    case `private`
    case `public`
}

/// Les réactions possibles à une publication ou à un commentaire.
public enum ReactionType: String, Codable, CaseIterable, Sendable {
    case like, fire, strong
    /// Pour les courses. Les serveurs d'avant la v74 la refusent : proposée seulement s'ils l'annoncent.
    case fast
}

public enum ReportEntityType: String, Codable, CaseIterable, Sendable {
    case post, comment, profile
}

public enum ReportReason: String, Codable, CaseIterable, Sendable {
    case spam, abuse, harassment, misinformation, other
}

// MARK: Personnes

/// Un utilisateur tel que le social le montre (auteur, ami, résultat de recherche).
public struct SocialUser: Decodable, Equatable, Hashable, Sendable {
    public var id: String
    public var username: String?
    public var displayName: String?
    public var avatarUrl: String?
    public var bio: String?
    public var socialVisibility: String?

    public init(id: String, username: String? = nil, displayName: String? = nil, avatarUrl: String? = nil,
                bio: String? = nil, socialVisibility: String? = nil) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarUrl = avatarUrl
        self.bio = bio
        self.socialVisibility = socialVisibility
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "userId", "user_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Utilisateur sans id"))
        }
        self.id = id.rawValue
        username = c.loose(String.self, "username")
        displayName = c.loose(String.self, "displayName", "name")
        avatarUrl = c.loose(String.self, "avatarUrl", "avatar_url", "avatar")
        bio = c.loose(String.self, "bio")
        socialVisibility = c.loose(String.self, "socialVisibility", "visibility")
    }

    public var visibility: SocialVisibility? { socialVisibility.flatMap(SocialVisibility.init(rawValue:)) }

    /// Le nom à afficher : le nom choisi, sinon le pseudo.
    public var shownName: String? { displayName ?? username }
}

/// Lit un utilisateur posé directement ou sous une clé (`user`, `friend`, `author`…).
func decodeUser(from decoder: Decoder, keys: [String]) -> SocialUser? {
    if let c = try? decoder.container(keyedBy: LooseKey.self), let nested = c.loose(SocialUser.self, keys) {
        return nested
    }
    return try? SocialUser(from: decoder)
}

// MARK: Réactions

/// Les réactions d'un élément : combien de chaque type, et lesquelles sont les miennes.
/// Accepte `{ counts: {fire: 3}, mine: ["fire"] }` comme `[{ type: "fire", count: 3, reactedByMe: true }]`.
public struct ReactionSummary: Decodable, Equatable, Sendable {
    public var counts: [String: Int]
    public var mine: [String]
    /// Les réactions que le serveur accepte (absent des anciens serveurs).
    public var accepted: [String]?

    public init(counts: [String: Int] = [:], mine: [String] = [], accepted: [String]? = nil) {
        self.counts = counts
        self.mine = mine
        self.accepted = accepted
    }

    private struct Row: Decodable {
        let type: String?
        let count: Int?
        let mine: Bool?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            type = c.loose(String.self, "type", "reactionType", "reaction")
            count = c.looseInt("count", "total")
            mine = c.loose(Bool.self, "reactedByMe", "mine", "byMe", "isMine")
        }
    }

    public init(from decoder: Decoder) throws {
        if let rows = try? decoder.singleValueContainer().decode([Row].self) {
            var counts: [String: Int] = [:]
            var mine: [String] = []
            for row in rows {
                guard let type = row.type else { continue }
                counts[type, default: 0] += row.count ?? 1
                if row.mine == true { mine.append(type) }
            }
            self.init(counts: counts, mine: mine)
            return
        }
        let c = try decoder.container(keyedBy: LooseKey.self)
        var counts: [String: Int] = [:]
        if let raw = c.loose([String: Double].self, "byType", "counts", "totals") {
            counts = raw.mapValues { Int($0.rounded()) }
        }
        var mine = c.loose([String].self, "mine", "myReactions", "reactedByMe") ?? []
        if mine.isEmpty, let single = c.loose(String.self, "mine", "myReaction") { mine = [single] }
        self.init(counts: counts, mine: mine, accepted: c.loose([String].self, "types", "accepted"))
    }

    /// Les réactions à proposer.
    public var choices: [ReactionType] {
        guard let accepted else { return [.like, .fire, .strong] }
        return ReactionType.allCases.filter { accepted.contains($0.rawValue) }
    }

    public func count(for type: ReactionType) -> Int { counts[type.rawValue] ?? 0 }
    public func isMine(_ type: ReactionType) -> Bool { mine.contains(type.rawValue) }
    public var total: Int { counts.values.reduce(0, +) }

    /// Ma réaction affichée (une seule par personne dans l'app, même si le serveur en accepte plusieurs).
    public var myReaction: ReactionType? { ReactionType.allCases.first(where: isMine) }

    /// Les bascules à faire pour n'avoir plus que `target` (nil : plus aucune réaction).
    public func toggles(toReach target: ReactionType?) -> [ReactionType] {
        let removed = ReactionType.allCases.filter { isMine($0) && $0 != target }
        guard let target, !isMine(target) else { return removed }
        return removed + [target]
    }

    /// L'état affiché juste après un geste, avant la réponse du serveur.
    public func toggling(_ type: ReactionType) -> ReactionSummary {
        var copy = self
        if isMine(type) {
            copy.mine.removeAll { $0 == type.rawValue }
            copy.counts[type.rawValue] = max(0, count(for: type) - 1)
        } else {
            copy.mine.append(type.rawValue)
            copy.counts[type.rawValue] = count(for: type) + 1
        }
        return copy
    }
}

// MARK: Publications et séances partagées

/// Un exercice d'une séance partagée : sa série la plus lourde (échauffements exclus par le serveur).
public struct SharedExerciseLine: Decodable, Equatable, Sendable {
    public var name: String
    public var setCount: Int?
    public var topWeightKg: Double?
    public var topReps: Double?

    public init(name: String, setCount: Int? = nil, topWeightKg: Double? = nil, topReps: Double? = nil) {
        self.name = name
        self.setCount = setCount
        self.topWeightKg = topWeightKg
        self.topReps = topReps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        let raw = c.loose(String.self, "name", "exerciseName", "label")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Exercice sans nom"))
        }
        name = raw
        setCount = c.looseInt("setCount", "setsCount", "sets")
        topWeightKg = c.looseDouble("topWeightKg", "weightKg")
        topReps = c.looseDouble("topReps", "reps")
    }
}

/// Les types de record que le serveur publie avec une séance (texte brut gardé à côté).
public enum SharedRecordKind: String, CaseIterable, Sendable {
    case maxWeight = "max_weight_kg"
    case bestE1RM = "best_e1rm_kg"
    case maxReps = "max_reps"
    case maxVolume = "max_volume_kg"
}

/// Un record battu pendant une séance partagée (une ligne par exercice, choisie par le serveur).
public struct SharedPersonalRecord: Decodable, Equatable, Sendable {
    public var exerciseName: String
    public var prType: String?
    public var value: Double
    /// `kg` ou `reps` (texte brut).
    public var unit: String?

    public init(exerciseName: String, prType: String? = nil, value: Double, unit: String? = nil) {
        self.exerciseName = exerciseName
        self.prType = prType
        self.value = value
        self.unit = unit
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        let name = c.loose(String.self, "exerciseName", "exercise", "name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let value = c.looseDouble("value", "valueNumeric") ?? 0
        guard !name.isEmpty, value > 0 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Record illisible"))
        }
        exerciseName = name
        self.value = value
        prType = c.loose(String.self, "prType", "type")
        unit = c.loose(String.self, "unit")
    }

    public var kind: SharedRecordKind? { prType.flatMap(SharedRecordKind.init(rawValue:)) }
    /// Vrai si la valeur est un nombre de répétitions (sinon des kilogrammes).
    public var isReps: Bool { unit?.lowercased() == "reps" || kind == .maxReps }
}

/// Un point du tracé d'une course (quand le serveur le donne : `{lat, lng}`, `{latitude, longitude}` ou `[lat, lng]`).
public struct SharedRoutePoint: Decodable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init(from decoder: Decoder) throws {
        if let pair = try? decoder.singleValueContainer().decode([Double].self), pair.count >= 2 {
            latitude = pair[0]
            longitude = pair[1]
            return
        }
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let lat = c.looseDouble("lat", "latitude"), let lon = c.looseDouble("lng", "lon", "longitude") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Point illisible"))
        }
        latitude = lat
        longitude = lon
    }
}

/// Le résumé d'une séance partagée, tel qu'une publication l'embarque (`workout`, ou `payload` d'un post
/// de type `workout` : exercices clés, records, rang de la séance). Tout est facultatif.
public struct SharedWorkoutSummary: Decodable, Equatable, Sendable {
    public var sessionId: String?
    public var name: String?
    public var entryDate: String?
    public var startedAt: String?
    public var completedAt: String?
    public var durationSec: Double?
    public var exerciseCount: Int?
    public var setCount: Int?
    public var totalVolumeKg: Double?
    public var prCount: Int?
    public var activeCalories: Double?
    /// Les exercices listés (le serveur en garde cinq au plus).
    public var exercises: [SharedExerciseLine]
    public var personalRecords: [SharedPersonalRecord]
    /// Le rang de la séance dans l'histoire de son auteur (« 347e séance »), figé au partage.
    public var sessionNumber: Int?
    /// Le jalon (tous les dix), quand c'en est un.
    public var milestone: Int?
    /// Course : pas encore servi par l'API (lu s'il arrive).
    public var distanceKm: Double?
    public var paceSecPerKm: Double?
    public var route: [SharedRoutePoint]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        sessionId = c.looseID("sessionId", "id")?.rawValue
        name = c.loose(String.self, "name", "title")
        entryDate = c.loose(String.self, "entryDate", "date")
        startedAt = c.loose(String.self, "startedAt")
        completedAt = c.loose(String.self, "completedAt", "finishedAt")
        durationSec = c.looseDouble("durationSec", "duration") ?? c.looseDouble("durationMin").map { $0 * 60 }
        let lines: [SharedExerciseLine] = c.loose([LossyElement<SharedExerciseLine>].self, "exercises")?.compactMap(\.value) ?? []
        let records: [SharedPersonalRecord] = c.loose([LossyElement<SharedPersonalRecord>].self, "personalRecords", "records", "prs")?.compactMap(\.value) ?? []
        exercises = lines
        personalRecords = records
        exerciseCount = c.looseInt("exerciseCount", "exercisesCount") ?? (lines.isEmpty ? nil : lines.count)
        setCount = c.looseInt("setCount", "setsCount", "sets")
        totalVolumeKg = c.looseDouble("totalVolumeKg", "volumeKg", "volume")
        prCount = c.looseInt("prCount", "prsCount", "recordsCount") ?? (records.isEmpty ? nil : records.count)
        if let energy = c.loose(SharedEnergy.self, "energy"), energy.activeCalories != nil {
            activeCalories = energy.activeCalories
        } else {
            activeCalories = c.looseDouble("activeCalories", "calories")
        }
        sessionNumber = c.looseInt("sessionNumber", "rank")
        milestone = c.looseInt("milestone")
        distanceKm = c.looseDouble("distanceKm", "distance_km") ?? c.looseDouble("distanceM", "distanceMeters").map { $0 / 1_000 }
        paceSecPerKm = c.looseDouble("paceSecPerKm", "avgPaceSecPerKm", "pace")
        route = c.loose([LossyElement<SharedRoutePoint>].self, "route", "path", "track")?.compactMap(\.value) ?? []
    }

    /// Les exercices que la troncature du serveur a laissés de côté (« +N autres »).
    public var hiddenExerciseCount: Int { max(0, (exerciseCount ?? 0) - exercises.count) }

    private struct SharedEnergy: Decodable {
        let activeCalories: Double?
    }
}

/// Une publication du fil ou d'un profil.
public struct SocialPost: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var author: SocialUser?
    public var content: String?
    public var visibility: String?
    public var mediaUrls: [String]
    public var createdAt: String?
    public var updatedAt: String?
    public var reactions: ReactionSummary
    public var commentCount: Int?
    public var workout: SharedWorkoutSummary?
    /// La séance partagée, quand la publication en porte une (`GET /social/posts/:id/workout`).
    public var sessionId: String?
    /// `text` ou `workout` (texte brut : un type inconnu se lit comme du texte).
    public var postType: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "postId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Publication sans id"))
        }
        self.id = id.rawValue
        author = c.loose(SocialUser.self, "author", "user", "actor")
        content = c.loose(String.self, "content", "text", "body")
        visibility = c.loose(String.self, "visibility")
        postType = c.loose(String.self, "postType", "post_type")
        mediaUrls = c.loose([String].self, "mediaUrls", "media") ?? []
        createdAt = c.loose(String.self, "createdAt")
        updatedAt = c.loose(String.self, "updatedAt")
        reactions = c.loose(ReactionSummary.self, "reactions") ?? ReactionSummary()
        commentCount = c.looseInt("commentCount", "commentsCount")
        // Un post « workout » porte sa séance dans `payload` (forme du serveur depuis la v54).
        workout = c.loose(SharedWorkoutSummary.self, "workout", "session", "sharedWorkout")
            ?? (postType == "workout" ? c.loose(SharedWorkoutSummary.self, "payload") : nil)
        sessionId = c.looseID("sessionId", "workoutSessionId")?.rawValue ?? workout?.sessionId
    }

    public var visibilityValue: SocialVisibility? { visibility.flatMap(SocialVisibility.init(rawValue:)) }
}

/// Un élément du fil d'actualité. Le fil peut rendre des publications nues ou des éléments typés
/// qui embarquent une publication (`post`) : les deux formes donnent le même modèle.
public struct FeedItem: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `post`, `workout`, `badge`, `pr`… (texte brut : un nouveau type ne casse rien).
    public var type: String?
    public var createdAt: String?
    public var author: SocialUser?
    public var content: String?
    public var visibility: String?
    public var post: SocialPost?
    public var workout: SharedWorkoutSummary?
    public var reactions: ReactionSummary
    public var commentCount: Int?
    /// Pour un événement (`type` = `achievement`) : `badge_unlocked`, `level_up`, `pr`… (texte brut).
    public var eventType: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        let nested = c.loose(SocialPost.self, "post")
        let flat = try? SocialPost(from: decoder)
        guard let id = c.looseID("id")?.rawValue ?? nested?.id else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Élément de fil sans id"))
        }
        self.id = id
        type = c.loose(String.self, "type", "kind")
        createdAt = c.loose(String.self, "createdAt") ?? nested?.createdAt
        author = c.loose(SocialUser.self, "author", "user", "actor") ?? nested?.author
        content = c.loose(String.self, "content", "text", "title") ?? nested?.content
        visibility = c.loose(String.self, "visibility") ?? nested?.visibility
        post = nested ?? flat
        workout = c.loose(SharedWorkoutSummary.self, "workout", "session") ?? nested?.workout
        reactions = c.loose(ReactionSummary.self, "reactions") ?? nested?.reactions ?? ReactionSummary()
        commentCount = c.looseInt("commentCount", "commentsCount") ?? nested?.commentCount
        eventType = c.loose(String.self, "eventType", "event_type")
    }

    /// L'identifiant de publication à utiliser pour réagir ou commenter.
    public var postId: String { post?.id ?? id }

    /// Un événement automatique (badge, niveau…) : pas une publication, on n'y réagit pas.
    public var isAchievement: Bool {
        type?.lowercased() == "achievement" || id.hasPrefix("event:")
    }

    /// Réactions et commentaires n'existent que sur les publications.
    public var allowsInteraction: Bool { !isAchievement }
}

/// La séance complète d'une publication (lecture seule).
public struct SharedWorkoutDetail: Decodable, Equatable, Sendable {
    public struct Exercise: Decodable, Equatable, Sendable {
        public var name: String?
        public var exerciseId: String?
        public var supersetGroup: String?
        public var restSecDefault: Double?
        public var sets: [WorkoutSet]

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            name = c.loose(String.self, "name", "label")
            exerciseId = c.looseID("exerciseId", "id")?.rawValue
            supersetGroup = c.loose(String.self, "supersetGroup")
            restSecDefault = c.looseDouble("restSecDefault")
            sets = c.loose([LossyElement<WorkoutSet>].self, "sets")?.compactMap(\.value) ?? []
        }
    }

    public struct WorkoutSet: Decodable, Equatable, Sendable {
        public var reps: Double?
        public var weightKg: Double?
        public var durationSec: Double?
        public var distanceKm: Double?
        public var setType: String?
        public var restSec: Double?
        /// Le cœur n'est donné qu'à l'auteur de la séance.
        public var avgHr: Double?
        public var maxHr: Double?
        public var caloriesBurned: Double?
        public var elevationGainM: Double?
    }

    public var id: String?
    public var name: String?
    public var entryDate: String?
    public var durationSec: Double?
    public var exercises: [Exercise]

    public init(from decoder: Decoder) throws {
        let outer = try decoder.container(keyedBy: LooseKey.self)
        // `{ workout: {…} }`, `{ session: {…} }` ou la séance elle-même.
        if let inner = outer.loose(Inner.self, "workout", "session") {
            self = inner.detail
            return
        }
        // La séance elle-même ; `{}` donne une séance vide plutôt qu'une erreur.
        self = Inner.detail(from: outer)
    }

    private init(id: String?, name: String?, entryDate: String?, durationSec: Double?, exercises: [Exercise]) {
        self.id = id
        self.name = name
        self.entryDate = entryDate
        self.durationSec = durationSec
        self.exercises = exercises
    }

    private struct Totals: Decodable {
        var durationSec: Double?
    }

    private struct Inner: Decodable {
        let detail: SharedWorkoutDetail

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            guard c.allKeys.contains(where: { ["exercises", "name", "id"].contains($0.stringValue) }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Pas une séance"))
            }
            detail = Self.detail(from: c)
        }

        static func detail(from c: KeyedDecodingContainer<LooseKey>) -> SharedWorkoutDetail {
            SharedWorkoutDetail(
                id: c.looseID("id", "sessionId")?.rawValue,
                name: c.loose(String.self, "name", "title"),
                entryDate: c.loose(String.self, "entryDate", "date"),
                durationSec: c.looseDouble("durationSec", "duration")
                    ?? c.loose(Totals.self, "totals")?.durationSec.flatMap { $0 > 0 ? $0 : nil },
                exercises: c.loose([LossyElement<Exercise>].self, "exercises")?.compactMap(\.value) ?? []
            )
        }
    }
}

// MARK: Commentaires

public struct SocialComment: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var postId: String?
    public var parentCommentId: String?
    public var author: SocialUser?
    public var content: String?
    public var createdAt: String?
    public var updatedAt: String?
    public var reactions: ReactionSummary
    public var replies: [SocialComment]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "commentId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Commentaire sans id"))
        }
        self.id = id.rawValue
        postId = c.looseID("postId")?.rawValue
        parentCommentId = c.looseID("parentCommentId", "parentId")?.rawValue
        author = c.loose(SocialUser.self, "author", "user")
        content = c.loose(String.self, "content", "text", "body")
        createdAt = c.loose(String.self, "createdAt")
        updatedAt = c.loose(String.self, "updatedAt")
        reactions = c.loose(ReactionSummary.self, "reactions") ?? ReactionSummary()
        replies = c.loose([LossyElement<SocialComment>].self, "replies")?.compactMap(\.value) ?? []
    }
}

// MARK: Amis

/// Un ami : l'utilisateur, et depuis quand.
public struct Friend: Decodable, Equatable, Identifiable, Sendable {
    public var user: SocialUser
    public var since: String?

    public var id: String { user.id }

    public init(from decoder: Decoder) throws {
        guard let user = decodeUser(from: decoder, keys: ["friend", "user", "profile"]) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Ami illisible"))
        }
        self.user = user
        let c = try decoder.container(keyedBy: LooseKey.self)
        since = c.loose(String.self, "since", "friendsSince", "createdAt", "acceptedAt")
    }
}

public struct FriendRequest: Decodable, Equatable, Identifiable, Sendable {
    public enum Direction: String, Sendable { case received, sent }

    public var id: String
    public var from: SocialUser?
    public var to: SocialUser?
    public var status: String?
    public var createdAt: String?
    /// Telle que rendue par le serveur, si elle l'est (`incoming`, `outgoing`, `received`, `sent`…).
    public var rawDirection: String?
    /// Le serveur accepte une relance (demande sans réponse depuis quelques jours). Absent : pas de relance.
    public var canRemind: Bool

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "requestId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Demande sans id"))
        }
        self.id = id.rawValue
        from = c.loose(SocialUser.self, "from", "requester", "sender", "fromUser")
        to = c.loose(SocialUser.self, "to", "addressee", "recipient", "toUser")
        status = c.loose(String.self, "status")
        createdAt = c.loose(String.self, "createdAt")
        rawDirection = c.loose(String.self, "direction", "type")
        canRemind = c.loose(Bool.self, "canRemind") ?? false
    }

    var parsedDirection: Direction? {
        switch rawDirection?.lowercased() {
        case "received", "incoming", "inbound", "in": return .received
        case "sent", "outgoing", "outbound", "out": return .sent
        default: return nil
        }
    }

    /// L'autre personne : l'expéditeur d'une demande reçue, le destinataire d'une demande envoyée.
    public func otherUser(direction: Direction) -> SocialUser? {
        direction == .received ? from : to
    }
}

/// `GET /social/friends/requests` : reçues et envoyées, quelle que soit la forme de la réponse.
public struct FriendRequests: Decodable, Equatable, Sendable {
    public var received: [FriendRequest]
    public var sent: [FriendRequest]

    public init(received: [FriendRequest] = [], sent: [FriendRequest] = []) {
        self.received = received
        self.sent = sent
    }

    public init(from decoder: Decoder) throws {
        // Forme 1 : `{ received: […], sent: […] }` (ou incoming / outgoing).
        if let c = try? decoder.container(keyedBy: LooseKey.self) {
            let received = c.loose([LossyElement<FriendRequest>].self, "received", "incoming", "inbound")
            let sent = c.loose([LossyElement<FriendRequest>].self, "sent", "outgoing", "outbound")
            if received != nil || sent != nil {
                self.init(received: received?.compactMap(\.value) ?? [], sent: sent?.compactMap(\.value) ?? [])
                return
            }
        }
        // Forme 2 : une seule liste, chaque demande dit son sens.
        let flat = try LooseList<FriendRequest>(from: decoder)
        self.init(
            received: flat.items.filter { $0.parsedDirection == .received },
            sent: flat.items.filter { $0.parsedDirection == .sent }
        )
    }
}

/// `GET /social/users/:userId/activity-summary` : le profil d'une personne tel que j'ai le droit de le voir.
/// Le serveur range les chiffres dans `stats` et `streaks` ; les anciennes formes à plat sont encore lues.
public struct FriendActivitySummary: Decodable, Equatable, Sendable {
    /// Ce qui me lie à cette personne.
    public struct Relationship: Decodable, Equatable, Sendable {
        public var isSelf: Bool
        public var isFriend: Bool
        /// `none`, `pending`, `accepted`, `declined`, `blocked`, `self` (texte brut).
        public var status: String?
        /// `outgoing` (ma demande) ou `incoming` (la sienne).
        public var direction: String?
        public var requestId: String?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            isSelf = c.loose(Bool.self, "isSelf") ?? false
            isFriend = c.loose(Bool.self, "isFriend") ?? false
            status = c.loose(String.self, "status")
            direction = c.loose(String.self, "direction")
            requestId = c.looseID("requestId")?.rawValue
        }
    }

    private struct Access: Decodable {
        let canViewDetails: Bool?
        let visibility: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            canViewDetails = c.loose(Bool.self, "canViewDetails")
            visibility = c.loose(String.self, "visibility")
        }
    }

    private struct Stats: Decodable {
        let workouts: Int?
        let badges: Int?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LooseKey.self)
            workouts = c.looseInt("workouts")
            badges = c.looseInt("badges")
        }
    }

    public var user: SocialUser?
    public var workoutsCount: Int?
    public var lastWorkoutAt: String?
    public var currentStreak: Int?
    /// Tous ses badges ; `badges` n'en donne que les derniers.
    public var badgeCount: Int?
    public var badges: [Badge]
    public var relationship: Relationship?
    /// Faux si la personne garde le détail de son profil pour d'autres.
    public var canViewDetails: Bool
    public var visibility: SocialVisibility?
    public var raw: JSONValue

    public init(from decoder: Decoder) throws {
        raw = try JSONValue(from: decoder)
        let c = try? decoder.container(keyedBy: LooseKey.self)
        user = c?.loose(SocialUser.self, "user", "profile")
        let stats = c?.loose(Stats.self, "stats")
        workoutsCount = c?.looseInt("workoutsCount", "sessionsCount", "workouts") ?? stats?.workouts
        lastWorkoutAt = c?.loose(String.self, "lastWorkoutAt", "lastSessionAt", "lastActivityAt")
        let streaks = c?.loose([LossyElement<GamificationSummary.Streak>].self, "streaks")?.compactMap(\.value) ?? []
        // La même série que dans le reste de l'app : les jours notés d'affilée.
        currentStreak = c?.looseInt("currentStreak", "streak") ?? streaks.first { $0.key == "logging" }?.current
            ?? (stats == nil ? nil : 0)
        badges = c?.loose([LossyElement<Badge>].self, "badges")?.compactMap(\.value) ?? []
        badgeCount = stats?.badges ?? (badges.isEmpty ? nil : badges.count)
        relationship = c?.loose(Relationship.self, "relationship")
        let access = c?.loose(Access.self, "access")
        canViewDetails = access?.canViewDetails ?? true
        visibility = (access?.visibility ?? user?.socialVisibility).flatMap(SocialVisibility.init(rawValue:))
    }
}

// MARK: Notifications

public struct SocialNotification: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    /// `friend_request`, `reaction`, `comment`… (texte brut).
    public var type: String?
    public var createdAt: String?
    public var readAt: String?
    public var actor: SocialUser?
    public var postId: String?
    public var commentId: String?
    public var message: String?
    public var data: JSONValue?
    private var readFlag: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        guard let id = c.looseID("id", "notificationId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Notification sans id"))
        }
        self.id = id.rawValue
        type = c.loose(String.self, "type", "kind")
        createdAt = c.loose(String.self, "createdAt")
        readAt = c.loose(String.self, "readAt")
        readFlag = c.loose(Bool.self, "read", "isRead")
        actor = c.loose(SocialUser.self, "actor", "relatedUser", "fromUser", "user")
        let payload = try? c.nestedContainer(keyedBy: LooseKey.self, forKey: LooseKey("payload"))
        postId = c.looseID("postId")?.rawValue ?? payload?.looseID("postId")?.rawValue
        commentId = c.looseID("commentId")?.rawValue ?? payload?.looseID("commentId")?.rawValue
        message = c.loose(String.self, "message", "text", "body")
        data = c.loose(JSONValue.self, "data", "payload")
    }

    public var isRead: Bool { readFlag ?? (readAt != nil) }
}

// MARK: Corps d'écriture

public struct CreatePostBody: Encodable, Equatable, Sendable {
    public var content: String
    public var visibility: SocialVisibility
    public var mediaUrls: [String]

    public init(content: String, visibility: SocialVisibility = .friends, mediaUrls: [String] = []) {
        self.content = content
        self.visibility = visibility
        self.mediaUrls = mediaUrls
    }
}

public struct UpdatePostBody: Encodable, Equatable, Sendable {
    public var content: String?
    public var visibility: SocialVisibility?
    public var mediaUrls: [String]?

    public init(content: String? = nil, visibility: SocialVisibility? = nil, mediaUrls: [String]? = nil) {
        self.content = content
        self.visibility = visibility
        self.mediaUrls = mediaUrls
    }
}

public struct ShareWorkoutBody: Encodable, Equatable, Sendable {
    public var visibility: SocialVisibility?
    public var note: String?

    public init(visibility: SocialVisibility? = .friends, note: String? = nil) {
        self.visibility = visibility
        self.note = note
    }
}

public struct CreateCommentBody: Encodable, Equatable, Sendable {
    public var content: String
    public var parentCommentId: String?

    public init(content: String, parentCommentId: String? = nil) {
        self.content = content
        self.parentCommentId = parentCommentId
    }
    private enum CodingKeys: String, CodingKey { case content, parentCommentId }

    /// `parentCommentId` est toujours écrit (`null` pour un commentaire de premier niveau), comme dans la doc.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(content, forKey: .content)
        try c.encode(parentCommentId, forKey: .parentCommentId)
    }
}

public struct ReportBody: Encodable, Equatable, Sendable {
    public var entityType: ReportEntityType
    public var entityId: String
    public var reason: ReportReason
    public var details: String?

    public init(entityType: ReportEntityType, entityId: String, reason: ReportReason, details: String? = nil) {
        self.entityType = entityType
        self.entityId = entityId
        self.reason = reason
        self.details = details
    }
}

// MARK: Pagination par `before`

/// Le fil, les publications, les commentaires et les notifications se paginent par `before` :
/// l'horodatage du dernier élément reçu.
public enum BeforePagination {
    /// Le `before` de la page suivante, ou `nil` s'il n'y en a plus (page incomplète, ou horodatage absent).
    public static func nextBefore<Item>(after page: [Item], limit: Int, timestamp: (Item) -> String?) -> String? {
        guard limit > 0, page.count >= limit, let last = page.last else { return nil }
        return timestamp(last)
    }

    /// Ajoute une page à la liste affichée sans doublon (un élément arrivé entre deux pages).
    public static func appending<Item, ID: Hashable>(_ page: [Item], to existing: [Item], id: (Item) -> ID) -> [Item] {
        var seen = Set(existing.map(id))
        var result = existing
        for item in page where seen.insert(id(item)).inserted {
            result.append(item)
        }
        return result
    }
}
