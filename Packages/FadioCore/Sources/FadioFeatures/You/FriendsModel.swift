import Foundation
import Observation

/// Une demande d'ami telle que l'écran la montre.
public struct RequestRow: Equatable, Identifiable, Sendable {
    public var id: String
    public var person: PersonRow?
    public var createdAt: Date?
    /// Une relance est possible (demande envoyée, sans réponse depuis quelques jours).
    public var canRemind: Bool

    public init(id: String, person: PersonRow?, createdAt: Date? = nil, canRemind: Bool = false) {
        self.id = id
        self.person = person
        self.createdAt = createdAt
        self.canRemind = canRemind
    }
}

/// Amis, demandes reçues et envoyées, recherche : toutes les décisions s'affichent tout de suite.
public struct FriendsState: Equatable, Sendable {
    public var friends: [PersonRow]
    public var received: [RequestRow]
    public var sent: [RequestRow]
    /// Pseudos à qui une demande vient d'être envoyée (en attente de la file).
    public var pendingInvites: [String]

    public init(friends: [PersonRow] = [], received: [RequestRow] = [], sent: [RequestRow] = [], pendingInvites: [String] = []) {
        self.friends = friends
        self.received = received
        self.sent = sent
        self.pendingInvites = pendingInvites
    }

    public init(friends: [Friend], requests: FriendRequests) {
        self.init(
            friends: friends.map { PersonRow($0.user) }.sorted(by: FriendsState.byName),
            received: requests.received.map { RequestRow(id: $0.id, person: $0.otherUser(direction: .received).map(PersonRow.init), createdAt: SocialTime.date($0.createdAt)) },
            sent: requests.sent.map {
                RequestRow(id: $0.id, person: $0.otherUser(direction: .sent).map(PersonRow.init),
                           createdAt: SocialTime.date($0.createdAt), canRemind: $0.canRemind)
            }
        )
    }

    static func byName(_ a: PersonRow, _ b: PersonRow) -> Bool {
        (a.title ?? "").localizedCaseInsensitiveCompare(b.title ?? "") == .orderedAscending
    }

    /// Accepter : la demande quitte la liste, la personne rejoint les amis.
    public mutating func accept(_ requestID: String) {
        guard let index = received.firstIndex(where: { $0.id == requestID }) else { return }
        let request = received.remove(at: index)
        if let person = request.person, !friends.contains(where: { $0.id == person.id }) {
            friends.append(person)
            friends.sort(by: FriendsState.byName)
        }
    }

    public mutating func decline(_ requestID: String) {
        received.removeAll { $0.id == requestID }
    }

    /// Relancée : le bouton disparaît, le serveur dira quand on peut recommencer.
    public mutating func remind(_ requestID: String) {
        guard let index = sent.firstIndex(where: { $0.id == requestID }) else { return }
        sent[index].canRemind = false
    }

    /// Garde les invitations pas encore connues du serveur : les autres sont déjà dans `sent` ou `friends`.
    mutating func keepPending(_ invites: [String]) {
        let known = Set((friends + sent.compactMap(\.person)).compactMap { $0.username?.lowercased() })
        pendingInvites = invites.filter { !known.contains($0.lowercased()) }
    }

    public mutating func remove(_ userID: String) {
        friends.removeAll { $0.id == userID }
    }

    /// Bloquer : la personne disparaît de partout.
    public mutating func block(_ userID: String) {
        friends.removeAll { $0.id == userID }
        received.removeAll { $0.person?.id == userID }
        sent.removeAll { $0.person?.id == userID }
    }

    /// La relation affichée sur un résultat de recherche.
    public func relation(to person: PersonRow) -> Relation {
        if friends.contains(where: { $0.id == person.id }) { return .friend }
        if received.contains(where: { $0.person?.id == person.id }) { return .requestReceived }
        if sent.contains(where: { $0.person?.id == person.id }) { return .requestSent }
        if let username = person.username?.lowercased(), pendingInvites.contains(where: { $0.lowercased() == username }) { return .requestSent }
        return .none
    }

    public enum Relation: Equatable, Sendable { case none, friend, requestSent, requestReceived }
}

@MainActor
@Observable
public final class FriendsModel {
    public private(set) var state: Loadable<FriendsState> = .idle
    public private(set) var searchResults: Loadable<[PersonRow]> = .idle
    public var writeError: APIError?

    private let context: FadioContext
    private let currentUserID: String?

    public init(context: FadioContext, currentUserID: String?) {
        self.context = context
        self.currentUserID = currentUserID
    }

    public var value: FriendsState { state.value ?? FriendsState() }

    public func load() async {
        state.startLoading()
        let reader = context.reader
        async let friends: Loadable<LooseList<Friend>> = reader.load(Endpoints.friends(), previous: .idle)
        async let requests: Loadable<FriendRequests> = reader.load(Endpoints.friendRequests(), previous: .idle)
        let (f, r) = await (friends, requests)
        switch (f, r) {
        case (.loaded(let list, let s1), .loaded(let reqs, let s2)):
            var fresh = FriendsState(friends: list.items, requests: reqs)
            fresh.keepPending(value.pendingInvites)
            state = .loaded(fresh, isStale: s1 || s2)
        case (.failed(let error, _), _), (_, .failed(let error, _)):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }

    /// Ce qui part au serveur : « @lea » se cherche comme « lea ».
    public static func searchText(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "@")))
    }

    /// Recherche d'utilisateurs (en ligne : pas de cache, la réponse dépend du texte).
    public func search(_ text: String) async {
        let query = Self.searchText(text)
        guard query.count >= 2 else {
            searchResults = .idle
            return
        }
        searchResults.startLoading()
        do {
            let list: LooseList<SocialUser> = try await context.reader.fetchLive(Endpoints.searchUsers(query: query, limit: 20))
            guard !Task.isCancelled else { return }
            searchResults = .loaded(list.items.filter { $0.id != currentUserID }.map(PersonRow.init), isStale: false)
        } catch {
            guard !Task.isCancelled else { return }
            searchResults = .failed(error.socialAPIError, previous: searchResults.value)
        }
    }

    public func invite(_ person: PersonRow, label: String? = nil) async {
        guard let username = person.username else { return }
        await perform(label: label, change: { $0.pendingInvites.append(username) }) {
            try Endpoints.sendFriendRequest(username: username)
        }
    }

    /// Ajoute un ami par son pseudo (sans passer par la recherche).
    public func invite(username: String, label: String? = nil) async {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !name.isEmpty else { return }
        await perform(label: label, change: { $0.pendingInvites.append(name) }) {
            try Endpoints.sendFriendRequest(username: name)
        }
    }

    public func accept(_ request: RequestRow, label: String? = nil) async {
        await perform(label: label, change: { $0.accept(request.id) }) { Endpoints.acceptFriendRequest(id: request.id) }
    }

    public func decline(_ request: RequestRow, label: String? = nil) async {
        await perform(label: label, change: { $0.decline(request.id) }) { Endpoints.declineFriendRequest(id: request.id) }
    }

    public func remind(_ request: RequestRow, label: String? = nil) async {
        guard request.canRemind else { return }
        await perform(label: label, change: { $0.remind(request.id) }) { Endpoints.remindFriendRequest(id: request.id) }
    }

    public func remove(_ person: PersonRow, label: String? = nil) async {
        await perform(label: label, change: { $0.remove(person.id) }) { Endpoints.removeFriend(userId: person.id) }
    }

    public func block(_ person: PersonRow, label: String? = nil) async {
        await perform(label: label, change: { $0.block(person.id) }) { Endpoints.blockUser(userId: person.id) }
    }

    public func report(_ person: PersonRow, reason: ReportReason, details: String? = nil, label: String? = nil) async {
        await perform(label: label, change: { _ in }) {
            try Endpoints.report(ReportBody(entityType: .profile, entityId: person.id, reason: reason, details: details))
        }
    }

    private func perform(label: String?, change: (inout FriendsState) -> Void, request: () throws -> APIRequest) async {
        let previous = state
        if case .idle = state { state = .loaded(FriendsState(), isStale: false) }
        state.socialModify(change)
        do {
            try await context.writer.enqueue(try request(), label: label)
        } catch {
            state = previous
            writeError = error.socialAPIError
        }
    }
}
