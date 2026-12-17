import Foundation
import Observation

/// Des notifications regroupées : « Léa et 2 autres ont réagi à ta publication ».
public struct NotificationGroup: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case reaction, comment, reply, mention, friendRequest, friendAccepted, badge, other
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
    public var latest: Date?
    public var isRead: Bool

    /// Les autres personnes, au-delà de la première nommée.
    public var otherActorCount: Int { max(0, actors.count - 1) }

    /// Où mène un appui.
    public var target: YouSheet? {
        switch kind {
        case .reaction, .comment, .reply, .mention:
            return postID.map { YouSheet.comments(postId: $0) }
        case .friendRequest:
            return .friends
        case .friendAccepted:
            return actors.first.map { YouSheet.profile(userId: $0.id) }
        case .badge:
            return .badges
        case .other:
            return postID.map { YouSheet.comments(postId: $0) }
        }
    }

    static func kind(of type: String?) -> Kind {
        let t = (type ?? "").lowercased()
        if t.contains("friend") && (t.contains("accept") || t.contains("added")) { return .friendAccepted }
        if t.contains("friend") { return .friendRequest }
        if t.contains("reaction") || t.contains("react") || t.contains("like") { return .reaction }
        if t.contains("reply") { return .reply }
        if t.contains("comment") { return .comment }
        if t.contains("mention") { return .mention }
        if t.contains("badge") || t.contains("level") || t.contains("unlock") { return .badge }
        return .other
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
                    message: notification.message, latest: SocialTime.date(notification.createdAt), isRead: isRead(notification)))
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
