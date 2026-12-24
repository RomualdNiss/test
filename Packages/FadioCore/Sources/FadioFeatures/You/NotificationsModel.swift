import Foundation
import Observation

/// Des notifications regroupées : « Léa et 2 autres ont réagi à ta publication ».
public struct NotificationGroup: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        // Sociales : une personne en est l'auteur.
        case reaction, comment, reply, mention, friendRequest, friendAccepted, post, challenge
        // Les miennes : badge, niveau, objectif, série.
        case badge, levelUp, objective, streak
        // De Fadio : encouragement (la mascotte) ou information.
        case encouragement, system
        case other
    }

    public var id: String
    public var kind: Kind
    /// Le type brut du serveur (pour un type inconnu).
    public var rawType: String?
    public var actors: [PersonRow]
    public var notificationIDs: [String]
    public var postID: String?
    public var commentID: String?
    public var message: String?
    /// Les données utiles du `payload` (nom du badge, niveau, objectif…).
    public var details: NotificationDetails
    public var latest: Date?
    public var isRead: Bool

    public init(id: String, kind: Kind, rawType: String? = nil, actors: [PersonRow] = [], notificationIDs: [String] = [],
                postID: String? = nil, commentID: String? = nil, message: String? = nil,
                details: NotificationDetails = NotificationDetails(), latest: Date? = nil, isRead: Bool = false) {
        self.id = id
        self.kind = kind
        self.rawType = rawType
        self.actors = actors
        self.notificationIDs = notificationIDs.isEmpty ? [id] : notificationIDs
        self.postID = postID
        self.commentID = commentID
        self.message = message
        self.details = details
        self.latest = latest
        self.isRead = isRead
    }

    /// Les autres personnes, au-delà de la première nommée.
    public var otherActorCount: Int { max(0, actors.count - 1) }

    /// Ce que la ligne montre à gauche : la photo de l'auteur pour le social, sinon un visuel selon la nature.
    /// Jamais d'avatar vide : une notification sociale sans auteur connu prend la cloche.
    public var visual: NotificationVisual {
        switch kind {
        case .reaction, .comment, .reply, .mention, .friendRequest, .friendAccepted, .post, .challenge, .other:
            return actors.isEmpty ? .bell : .person
        case .badge: return .badge
        case .levelUp: return .level
        case .objective: return .objective
        case .streak: return .streak
        case .encouragement: return .mascot
        case .system: return .fadio
        }
    }

    /// Où mène un appui.
    public var target: YouSheet? {
        switch kind {
        case .reaction, .comment, .reply, .mention, .post:
            return postID.map { YouSheet.comments(postId: $0) }
        case .friendRequest:
            return .friends
        case .friendAccepted:
            return actors.first.map { YouSheet.profile(userId: $0.id) }
        case .badge, .levelUp:
            return .badges
        case .objective:
            return .objectives
        case .challenge:
            return .challenges
        case .streak, .encouragement, .system:
            return nil
        case .other:
            return postID.map { YouSheet.comments(postId: $0) }
        }
    }

    /// Un ami a rejoint mon défi (sinon, il m'invite au sien).
    public var isChallengeAccepted: Bool { kind == .challenge && (rawType ?? "").lowercased().contains("accept") }

    /// Le type du serveur → la nature. Types FitTrack : `social_post_reaction_received`,
    /// `social_comment_received`, `social_comment_reply_received`, `social_comment_reaction_received`,
    /// `social_post_published`, `friend_request_received`, `friend_request_accepted`, `badge_earned`,
    /// `level_up`, `objective_completed` ; les formes courtes (`reaction`, `badge_unlocked`…) passent aussi.
    static func kind(of type: String?) -> Kind {
        let t = (type ?? "").lowercased()
        if t.contains("friend") && (t.contains("accept") || t.contains("added")) { return .friendAccepted }
        if t.contains("friend") && (t.contains("request") || t.contains("invite")) { return .friendRequest }
        if t.contains("challenge") { return .challenge }
        if t.contains("reaction") || t.contains("react") || t.contains("like") { return .reaction }
        if t.contains("reply") { return .reply }
        if t.contains("comment") { return .comment }
        if t.contains("mention") { return .mention }
        if t.contains("post") && (t.contains("publish") || t.contains("new") || t.contains("shared")) { return .post }
        if t.contains("badge") || t.contains("unlock") || t.contains("achievement") { return .badge }
        if t.contains("level") { return .levelUp }
        if t.contains("objective") || t.contains("goal") { return .objective }
        if t.contains("streak") { return .streak }
        if t.contains("encourag") || t.contains("cheer") || t.contains("motivat") || t.contains("nudge") { return .encouragement }
        if t.contains("system") || t.contains("info") || t.contains("announce") || t.contains("welcome") || t.contains("fadio") {
            return .system
        }
        if t.contains("friend") { return .friendRequest }
        return .other
    }
}

/// Le visuel d'une notification (la vue choisit symbole, couleur ou image).
public enum NotificationVisual: Equatable, Sendable {
    /// La photo (ou les initiales) de la première personne.
    case person
    /// Pastille ambre de badge.
    case badge
    /// Passage de niveau.
    case level
    /// Objectif atteint.
    case objective
    /// Série.
    case streak
    /// La mascotte qui encourage.
    case mascot
    /// L'identité Fadio (information).
    case fadio
    /// Repli : la cloche.
    case bell
}

/// Ce que l'on garde du `payload` d'une notification pour l'afficher.
public struct NotificationDetails: Equatable, Sendable {
    public var badgeName: String?
    public var badgeKey: String?
    public var badgeTier: String?
    public var level: Int?
    public var objectiveTitle: String?
    public var reactionType: String?
    public var excerpt: String?
    public var streakDays: Int?

    public init(badgeName: String? = nil, badgeKey: String? = nil, badgeTier: String? = nil, level: Int? = nil, objectiveTitle: String? = nil,
                reactionType: String? = nil, excerpt: String? = nil, streakDays: Int? = nil) {
        self.badgeName = badgeName
        self.badgeKey = badgeKey
        self.badgeTier = badgeTier
        self.level = level
        self.objectiveTitle = objectiveTitle
        self.reactionType = reactionType
        self.excerpt = excerpt
        self.streakDays = streakDays
    }

    public init(_ data: JSONValue?) {
        guard case .object(let object)? = data else {
            self.init()
            return
        }
        func text(_ keys: String...) -> String? {
            for key in keys {
                if case .string(let value)? = object[key] {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }
        func int(_ keys: String...) -> Int? {
            for key in keys {
                switch object[key] {
                case .number(let value)? where value.isFinite: return Int(value.rounded())
                case .string(let value)?: if let number = Int(value) { return number }
                default: break
                }
            }
            return nil
        }
        // Un badge peut aussi venir imbriqué (`badge: { name, tier }`).
        var nestedBadgeName: String?
        var nestedBadgeKey: String?
        var nestedBadgeTier: String?
        if case .object(let badge)? = object["badge"] {
            if case .string(let name)? = badge["name"] ?? badge["title"] { nestedBadgeName = name }
            if case .string(let key)? = badge["key"] { nestedBadgeKey = key }
            if case .string(let tier)? = badge["tier"] { nestedBadgeTier = tier }
        }
        self.init(badgeName: text("badgeName", "badgeTitle") ?? nestedBadgeName,
                  badgeKey: text("badgeKey") ?? nestedBadgeKey,
                  badgeTier: text("tier", "badgeTier") ?? nestedBadgeTier,
                  level: int("level", "newLevel"),
                  objectiveTitle: text("title", "objectiveTitle"),
                  reactionType: text("reactionType", "reaction"),
                  excerpt: text("excerpt", "content"),
                  streakDays: int("streak", "days", "currentStreak"))
    }
}

public struct NotificationSection: Equatable, Identifiable, Sendable {
    public var day: DayKey?
    public var groups: [NotificationGroup]
    public var id: String { day?.rawValue ?? "unknown" }
}

public enum NotificationGrouping {
    /// Groupe par jour (fuseau du profil, plus récent d'abord), puis réunit dans un jour les réactions
    /// et commentaires sur une même publication. Les autres notifications restent seules.
    public static func sections(_ notifications: [SocialNotification], context: FadioContext,
                                isRead: (SocialNotification) -> Bool = { $0.isRead }) -> [NotificationSection] {
        let sorted = notifications.sorted { (SocialTime.date($0.createdAt) ?? .distantPast) > (SocialTime.date($1.createdAt) ?? .distantPast) }
        var sections: [NotificationSection] = []
        for notification in sorted {
            let day = SocialTime.day(notification.createdAt, in: context)
            if sections.last?.day != day || sections.isEmpty {
                sections.append(NotificationSection(day: day, groups: []))
            }
            let kind = NotificationGroup.kind(of: notification.type)
            let groupable = (kind == .reaction || kind == .comment) && notification.postId != nil
            let actor = notification.actor.map(PersonRow.init)
            var section = sections.removeLast()
            if groupable, let index = section.groups.firstIndex(where: { $0.kind == kind && $0.postID == notification.postId }) {
                var group = section.groups[index]
                if let actor, !group.actors.contains(where: { $0.id == actor.id }) { group.actors.append(actor) }
                group.notificationIDs.append(notification.id)
                group.isRead = group.isRead && isRead(notification)
                section.groups[index] = group
            } else {
                section.groups.append(NotificationGroup(
                    id: notification.id, kind: kind, rawType: notification.type, actors: actor.map { [$0] } ?? [],
                    notificationIDs: [notification.id], postID: notification.postId, commentID: notification.commentId,
                    message: notification.message, details: NotificationDetails(notification.data),
                    latest: SocialTime.date(notification.createdAt), isRead: isRead(notification)))
            }
            sections.append(section)
        }
        return sections
    }
}

/// Mes notifications : pages par `before`, lues une à une ou toutes, ouverture de la cible.
@MainActor
@Observable
public final class NotificationsModel {
    public private(set) var state: Loadable<[SocialNotification]> = .idle
    /// Identifiants marqués lus ici (en attente de la file).
    public private(set) var locallyRead: Set<String> = []
    public private(set) var allReadLocally = false
    public private(set) var canLoadMore = false
    public private(set) var isLoadingMore = false
    public var writeError: APIError?

    public let pageSize: Int
    private let context: FadioContext
    private var nextBefore: String?

    public init(context: FadioContext, pageSize: Int = 30) {
        self.context = context
        self.pageSize = pageSize
    }

    public var sections: [NotificationSection] {
        NotificationGrouping.sections(state.value ?? [], context: context, isRead: isRead)
    }

    /// Lue sur le serveur, ou marquée lue ici (en attente de la file).
    public func isRead(_ notification: SocialNotification) -> Bool {
        allReadLocally || locallyRead.contains(notification.id) || notification.isRead
    }

    public var unreadCount: Int {
        (state.value ?? []).filter { !isRead($0) }.count
    }

    public func load() async {
        state.startLoading()
        let result = await context.reader.load(Endpoints.socialNotifications(limit: pageSize), previous: Loadable<LooseList<SocialNotification>>.idle, as: LooseList<SocialNotification>.self)
        switch result {
        case .loaded(let list, let stale):
            state = .loaded(list.items, isStale: stale)
            nextBefore = BeforePagination.nextBefore(after: list.items, limit: pageSize, timestamp: \.createdAt)
            canLoadMore = nextBefore != nil
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }

    public func loadMore() async {
        guard let before = nextBefore, !isLoadingMore, case .loaded(let current, let stale) = state else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page: Fresh<LooseList<SocialNotification>> = try await context.reader.fetch(Endpoints.socialNotifications(before: before, limit: pageSize))
            state = .loaded(BeforePagination.appending(page.value.items, to: current, id: \.id), isStale: stale || page.isStale)
            nextBefore = BeforePagination.nextBefore(after: page.value.items, limit: pageSize, timestamp: \.createdAt)
            canLoadMore = nextBefore != nil
        } catch {
            canLoadMore = false
        }
    }

    /// Marque un groupe lu (une écriture par notification non lue).
    public func markRead(_ group: NotificationGroup, label: String? = nil) async {
        guard !group.isRead else { return }
        let known = Dictionary((state.value ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let unread = group.notificationIDs.filter { id in known[id].map { !isRead($0) } ?? !locallyRead.contains(id) }
        locallyRead.formUnion(unread)
        for id in unread {
            do {
                try await context.writer.enqueue(Endpoints.markNotificationRead(id: id), label: label)
            } catch {
                locallyRead.remove(id)
                writeError = error.socialAPIError
            }
        }
    }

    public func markAllRead(label: String? = nil) async {
        guard unreadCount > 0 else { return }
        allReadLocally = true
        do {
            try await context.writer.enqueue(Endpoints.markAllNotificationsRead(), label: label)
        } catch {
            allReadLocally = false
            writeError = error.socialAPIError
        }
    }
}
