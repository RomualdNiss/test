import Foundation
import Observation

/// Un commentaire tel que l'écran le montre : à plat, avec sa profondeur (0 ou 1, les réponses sous leur parent).
public struct CommentItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var parentID: String?
    public var author: PersonRow?
    public var content: String
    public var createdAt: Date?
    public var reactions: ReactionSummary
    public var depth: Int
    /// Écrit ici, pas encore confirmé par le serveur : ni modification, ni suppression, ni réaction.
    public var isPending: Bool
    public var isEdited: Bool

    public init(id: String, parentID: String? = nil, author: PersonRow? = nil, content: String, createdAt: Date? = nil,
                reactions: ReactionSummary = ReactionSummary(), depth: Int = 0, isPending: Bool = false, isEdited: Bool = false) {
        self.id = id
        self.parentID = parentID
        self.author = author
        self.content = content
        self.createdAt = createdAt
        self.reactions = reactions
        self.depth = depth
        self.isPending = isPending
        self.isEdited = isEdited
    }
}

/// Un commentaire et ses réponses : une seule carte à l'écran.
public struct CommentGroup: Equatable, Identifiable, Sendable {
    public var root: CommentItem
    public var replies: [CommentItem]
    public var id: String { root.id }
}

public enum CommentThread {
    /// La liste à plat, regroupée : chaque réponse avec le commentaire au-dessus d'elle.
    public static func groups(_ items: [CommentItem]) -> [CommentGroup] {
        items.reduce(into: []) { groups, item in
            if item.depth == 0 || groups.isEmpty {
                groups.append(CommentGroup(root: item, replies: []))
            } else {
                groups[groups.count - 1].replies.append(item)
            }
        }
    }

    /// Met les réponses sous leur parent, que le serveur les imbrique (`replies`) ou les rende à plat
    /// (`parentCommentId`). Ordre : celui du serveur pour les parents, chronologique pour les réponses.
    public static func flatten(_ comments: [SocialComment]) -> [CommentItem] {
        var all: [SocialComment] = []
        func collect(_ list: [SocialComment], parent: String?) {
            for var comment in list {
                if comment.parentCommentId == nil, let parent { comment.parentCommentId = parent }
                let replies = comment.replies
                comment.replies = []
                all.append(comment)
                collect(replies, parent: comment.id)
            }
        }
        collect(comments, parent: nil)

        let ids = Set(all.map(\.id))
        // Une réponse dont le parent est absent remonte au premier niveau.
        let roots = all.filter { $0.parentCommentId == nil || !ids.contains($0.parentCommentId!) }
        var children: [String: [SocialComment]] = [:]
        for comment in all where comment.parentCommentId.map(ids.contains) == true {
            children[rootID(of: comment, in: all), default: []].append(comment)
        }
        var result: [CommentItem] = []
        var seen = Set<String>()
        for root in roots where seen.insert(root.id).inserted {
            result.append(item(root, depth: 0))
            let replies = (children[root.id] ?? []).sorted { (SocialTime.date($0.createdAt) ?? .distantPast) < (SocialTime.date($1.createdAt) ?? .distantPast) }
            for reply in replies where seen.insert(reply.id).inserted {
                result.append(item(reply, depth: 1))
            }
        }
        return result
    }

    /// Le commentaire de premier niveau d'une chaîne de réponses (l'affichage n'a que deux niveaux).
    private static func rootID(of comment: SocialComment, in all: [SocialComment]) -> String {
        var current = comment
        var guardCount = 0
        while let parent = current.parentCommentId, let next = all.first(where: { $0.id == parent }), guardCount < 50 {
            current = next
            guardCount += 1
        }
        return current.id
    }

    static func item(_ comment: SocialComment, depth: Int) -> CommentItem {
        CommentItem(id: comment.id, parentID: comment.parentCommentId, author: comment.author.map(PersonRow.init),
                    content: comment.content ?? "", createdAt: SocialTime.date(comment.createdAt),
                    reactions: comment.reactions, depth: depth,
                    isEdited: comment.updatedAt != nil && comment.updatedAt != comment.createdAt)
    }
}

/// Les commentaires d'une publication : lire, répondre, modifier ou supprimer les siens, réagir, signaler.
@MainActor
@Observable
public final class CommentsModel {
    public private(set) var state: Loadable<[CommentItem]> = .idle
    public var writeError: APIError?
    /// Nombre de commentaires ajoutés (positif) ou retirés (négatif) ici, pour mettre à jour le fil.
    public private(set) var countDelta = 0

    public let postID: String
    private let context: FadioContext
    private let currentUser: PersonRow?

    public init(postID: String, context: FadioContext, currentUser: PersonRow?) {
        self.postID = postID
        self.context = context
        self.currentUser = currentUser
    }

    public var items: [CommentItem] { state.value ?? [] }

    public func load() async {
        state.startLoading()
        let result = await context.reader.load(Endpoints.postComments(postId: postID, limit: 100),
                                               previous: Loadable<LooseList<SocialComment>>.idle,
                                               as: LooseList<SocialComment>.self)
        let pending = items.filter(\.isPending)
        switch result {
        case .loaded(let list, let stale):
            let server = CommentThread.flatten(list.items)
            // Un commentaire en attente disparaît dès que le serveur rend le même (même auteur, même texte).
            let stillPending = pending.filter { local in
                !server.contains { $0.author?.id == local.author?.id && $0.content == local.content }
            }
            state = .loaded(server + stillPending, isStale: stale)
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }

    public func isMine(_ item: CommentItem) -> Bool {
        guard let me = currentUser?.id else { return false }
        return item.author?.id == me
    }

    /// Ajoute un commentaire (ou une réponse) : visible tout de suite, envoyé par la file.
    public func send(_ text: String, replyingTo parent: CommentItem? = nil, label: String? = nil) async -> Bool {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return false }
        // On répond toujours au commentaire de premier niveau (deux niveaux affichés).
        let parentID = parent.map { $0.parentID ?? $0.id }
        do {
            let request = try Endpoints.createComment(postId: postID, CreateCommentBody(content: content, parentCommentId: parentID))
            let write = try await context.writer.enqueue(request, label: label)
            let local = CommentItem(id: "pending-\(write.id.uuidString)", parentID: parentID, author: currentUser,
                                    content: content, createdAt: context.now(), depth: parentID == nil ? 0 : 1, isPending: true)
            state.socialModify { list in
                if let parentID, let index = list.lastIndex(where: { $0.id == parentID || $0.parentID == parentID }) {
                    list.insert(local, at: index + 1)
                } else {
                    list.append(local)
                }
            }
            if case .idle = state { state = .loaded([local], isStale: false) }
            countDelta += 1
            return true
        } catch {
            writeError = error.socialAPIError
            return false
        }
    }

    public func edit(_ item: CommentItem, to text: String, label: String? = nil) async {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isMine(item), !item.isPending, !content.isEmpty, content != item.content else { return }
        let previous = items
        state.socialModify { list in
            if let index = list.firstIndex(where: { $0.id == item.id }) {
                list[index].content = content
                list[index].isEdited = true
            }
        }
        do {
            try await context.writer.enqueue(try Endpoints.updateComment(id: item.id, content: content), label: label)
        } catch {
            state.socialModify { $0 = previous }
            writeError = error.socialAPIError
        }
    }

    /// Supprime un commentaire à soi (et ses réponses à l'écran).
    public func delete(_ item: CommentItem, label: String? = nil) async {
        guard isMine(item), !item.isPending else { return }
        let previous = items
        let removed = items.filter { $0.id == item.id || $0.parentID == item.id }.count
        state.socialModify { $0.removeAll { $0.id == item.id || $0.parentID == item.id } }
        do {
            try await context.writer.enqueue(Endpoints.deleteComment(id: item.id), label: label)
            countDelta -= removed
        } catch {
            state.socialModify { $0 = previous }
            writeError = error.socialAPIError
        }
    }

    /// Une seule réaction par personne : `target` remplace la mienne, nil la retire.
    /// Part toujours de l'état affiché, et s'arrête si le retrait échoue pour ne jamais en laisser deux.
    public func react(_ target: ReactionType?, on item: CommentItem, label: String? = nil) async {
        guard let start = items.first(where: { $0.id == item.id }) else { return }
        for type in start.reactions.toggles(toReach: target) {
            guard let current = items.first(where: { $0.id == item.id }) else { return }
            await toggleReaction(type, on: current, label: label)
            let after = items.first(where: { $0.id == item.id })
            guard after?.reactions.isMine(type) != current.reactions.isMine(type) else { return }
        }
    }

    public func toggleReaction(_ type: ReactionType, on item: CommentItem, label: String? = nil) async {
        guard !item.isPending, items.contains(where: { $0.id == item.id }) else { return }
        let wasMine = item.reactions.isMine(type)
        flip(type, on: item.id)
        do {
            let request = wasMine
                ? Endpoints.removeCommentReaction(commentId: item.id, type)
                : try Endpoints.reactToComment(commentId: item.id, type)
            try await context.writer.enqueue(request, label: label)
        } catch {
            flip(type, on: item.id)
            writeError = error.socialAPIError
        }
    }

    public func report(_ item: CommentItem, reason: ReportReason, label: String? = nil) async {
        guard !item.isPending else { return }
        do {
            try await context.writer.enqueue(try Endpoints.report(ReportBody(entityType: .comment, entityId: item.id, reason: reason)), label: label)
            state.socialModify { $0.removeAll { $0.id == item.id } }
        } catch {
            writeError = error.socialAPIError
        }
    }

    private func flip(_ type: ReactionType, on id: String) {
        state.socialModify { list in
            if let index = list.firstIndex(where: { $0.id == id }) {
                list[index].reactions = list[index].reactions.toggling(type)
            }
        }
    }
}
