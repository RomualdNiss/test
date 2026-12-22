import Foundation
import Observation

/// Le fil des amis : pages par `before`, réactions optimistes, suppression de ses publications, signalement.
@MainActor
@Observable
public final class FeedModel {
    public private(set) var state: Loadable<[FeedItem]> = .idle
    public private(set) var isLoadingMore = false
    public private(set) var canLoadMore = false
    /// Une écriture refusée tout de suite (hors file) : message à montrer.
    public var writeError: APIError?

    public let pageSize: Int
    private let context: FadioContext
    private let currentUserID: String?
    private var nextBefore: String?

    public init(context: FadioContext, currentUserID: String?, pageSize: Int = 20) {
        self.context = context
        self.currentUserID = currentUserID
        self.pageSize = pageSize
    }

    public var items: [FeedItem] { state.value ?? [] }

    public func load() async {
        state.startLoading()
        let result = await context.reader.load(Endpoints.socialFeed(limit: pageSize), previous: state.map { LooseList(items: $0) }, as: LooseList<FeedItem>.self)
        state = result.map(\.items)
        if let page = result.value?.items, case .loaded = result {
            nextBefore = BeforePagination.nextBefore(after: page, limit: pageSize, timestamp: \.createdAt)
            canLoadMore = nextBefore != nil
        }
    }

    public func loadMore() async {
        guard let before = nextBefore, !isLoadingMore, case .loaded(let current, let stale) = state else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page: Fresh<LooseList<FeedItem>> = try await context.reader.fetch(Endpoints.socialFeed(before: before, limit: pageSize))
            state = .loaded(BeforePagination.appending(page.value.items, to: current, id: \.id), isStale: stale || page.isStale)
            nextBefore = BeforePagination.nextBefore(after: page.value.items, limit: pageSize, timestamp: \.createdAt)
            canLoadMore = nextBefore != nil
        } catch {
            canLoadMore = false
        }
    }

    public func isMine(_ item: FeedItem) -> Bool {
        guard let currentUserID, let author = item.author?.id ?? item.post?.author?.id else { return false }
        return author == currentUserID
    }

    /// Une seule réaction par personne : `target` remplace la mienne, nil la retire.
    /// Part toujours de l'état affiché, et s'arrête si le retrait échoue pour ne jamais en laisser deux.
    public func react(_ target: ReactionType?, on item: FeedItem, label: String? = nil) async {
        guard let start = items.first(where: { $0.id == item.id }) else { return }
        for type in start.reactions.toggles(toReach: target) {
            guard let current = items.first(where: { $0.id == item.id }) else { return }
            await toggleReaction(type, on: current, label: label)
            let after = items.first(where: { $0.id == item.id })
            guard after?.reactions.isMine(type) != current.reactions.isMine(type) else { return }
        }
    }

    /// Ajoute ou retire une réaction : l'écran change tout de suite, l'envoi passe par la file.
    public func toggleReaction(_ type: ReactionType, on item: FeedItem, label: String? = nil) async {
        // Un événement automatique (badge, niveau) n'est pas une publication : rien à envoyer.
        guard item.allowsInteraction, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let wasMine = items[index].reactions.isMine(type)
        update { $0[index].reactions = $0[index].reactions.toggling(type) }
        do {
            let request = wasMine
                ? Endpoints.removePostReaction(postId: item.postId, type)
                : try Endpoints.reactToPost(postId: item.postId, type)
            try await context.writer.enqueue(request, label: label)
        } catch {
            // Rien n'a été gardé : on revient à l'état d'avant.
            if let again = items.firstIndex(where: { $0.id == item.id }) {
                update { $0[again].reactions = $0[again].reactions.toggling(type) }
            }
            writeError = error.socialAPIError
        }
    }

    public func delete(_ item: FeedItem, label: String? = nil) async {
        guard isMine(item) else { return }
        let before = items
        update { $0.removeAll { $0.id == item.id } }
        do {
            try await context.writer.enqueue(Endpoints.deletePost(id: item.postId), label: label)
        } catch {
            update { $0 = before }
            writeError = error.socialAPIError
        }
    }

    /// Signale une publication et la retire de l'écran.
    public func report(_ item: FeedItem, reason: ReportReason, details: String? = nil, label: String? = nil) async {
        guard item.allowsInteraction else { return }
        do {
            let body = ReportBody(entityType: .post, entityId: item.postId, reason: reason, details: details)
            try await context.writer.enqueue(try Endpoints.report(body), label: label)
            update { $0.removeAll { $0.id == item.id } }
        } catch {
            writeError = error.socialAPIError
        }
    }

    /// Le nombre de commentaires change (après un ajout dans la feuille des commentaires).
    public func adjustCommentCount(postId: String, by delta: Int) {
        guard let index = items.firstIndex(where: { $0.postId == postId }) else { return }
        update { $0[index].commentCount = max(0, ($0[index].commentCount ?? 0) + delta) }
    }

    private func update(_ change: (inout [FeedItem]) -> Void) {
        state.socialModify(change)
    }
}
