import Foundation
import Observation

/// Qui regarde un profil, pour l'aperçu « Voir mon profil comme ».
public enum SocialViewer: String, CaseIterable, Hashable, Sendable { case friend, everyone }

/// Ce qu'un profil montre, pour moi, un ami ou le public.
public struct SocialProfileSnapshot: Equatable, Sendable {
    public var person: PersonRow?
    public var bio: String?
    public var workouts: Int?
    public var streakDays: Int?
    public var badgeCount: Int?
    public var badges: [Badge]
    /// Faux : seuls la photo, le nom et le pseudo sont montrés.
    public var showsDetails: Bool
    public var visibility: SocialVisibility

    public init(_ summary: FriendActivitySummary) {
        person = summary.user.map(PersonRow.init)
        bio = summary.user?.bio.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        workouts = summary.workoutsCount
        streakDays = summary.currentStreak
        badgeCount = summary.badgeCount
        badges = summary.badges
        showsDetails = summary.canViewDetails
        visibility = summary.visibility ?? .friends
    }

    /// Mon profil vu par quelqu'un d'autre, avec la même règle que le serveur : public pour tous, amis pour les amis.
    public func seen(by viewer: SocialViewer, visibility: SocialVisibility) -> SocialProfileSnapshot {
        var copy = self
        copy.visibility = visibility
        copy.showsDetails = visibility == .public || (visibility == .friends && viewer == .friend)
        guard !copy.showsDetails else { return copy }
        copy.bio = nil
        copy.workouts = nil
        copy.streakDays = nil
        copy.badgeCount = nil
        copy.badges = []
        return copy
    }

    /// Les badges qui ne tiennent pas dans la rangée (« +6 »).
    public func hiddenBadges(shown: Int) -> Int { max(0, (badgeCount ?? badges.count) - min(shown, badges.count)) }
}

/// Le profil d'une personne (ou le mien) : ses chiffres, ses badges, ses publications visibles et ce qui nous lie.
@MainActor
@Observable
public final class FriendProfileModel {
    public enum Relation: Equatable, Sendable {
        case me, friend, requestSent, stranger, blocked
        case requestReceived(id: String)
    }

    public private(set) var summary: Loadable<FriendActivitySummary> = .idle
    public private(set) var posts: Loadable<[SocialPost]> = .idle
    public var writeError: APIError?
    /// Ce que je viens de décider ici, le temps que le serveur le sache.
    private var decided: Relation?

    public let userID: String
    private let context: FadioContext
    private let currentUserID: String?

    public init(userID: String, context: FadioContext, currentUserID: String? = nil) {
        self.userID = userID
        self.context = context
        self.currentUserID = currentUserID
    }

    public var snapshot: SocialProfileSnapshot? { summary.value.map(SocialProfileSnapshot.init) }

    /// nil tant que le serveur ne l'a pas dit : l'écran ne propose alors rien.
    public var relation: Relation? {
        if userID == currentUserID { return .me }
        return decided ?? summary.value?.relationship.map(Self.relation)
    }

    static func relation(_ value: FriendActivitySummary.Relationship) -> Relation {
        if value.isSelf { return .me }
        if value.isFriend { return .friend }
        switch value.status {
        case "pending":
            if value.direction == "incoming", let id = value.requestId { return .requestReceived(id: id) }
            return .requestSent
        case "blocked": return .blocked
        default: return .stranger
        }
    }

    public func load() async {
        summary.startLoading()
        posts.startLoading()
        let reader = context.reader
        let previous = summary
        let id = userID
        async let s = reader.load(Endpoints.friendActivitySummary(userId: id), previous: previous)
        async let p: Loadable<LooseList<SocialPost>> = reader.load(Endpoints.socialPosts(userId: id, limit: 20), previous: .idle)
        let (loadedSummary, loadedPosts) = await (s, p)
        summary = loadedSummary
        posts = loadedPosts.map(\.items)
        if let decided, summary.value?.relationship.map(Self.relation) == decided { self.decided = nil }
    }

    public func invite(label: String? = nil) async {
        guard let username = snapshot?.person?.username else { return }
        await perform(.requestSent, label: label) { try Endpoints.sendFriendRequest(username: username) }
    }

    public func accept(label: String? = nil) async {
        guard case .requestReceived(let id)? = relation else { return }
        await perform(.friend, label: label) { Endpoints.acceptFriendRequest(id: id) }
    }

    public func remove(label: String? = nil) async {
        await perform(.stranger, label: label) { Endpoints.removeFriend(userId: self.userID) }
    }

    public func block(label: String? = nil) async {
        await perform(.blocked, label: label) { Endpoints.blockUser(userId: self.userID) }
    }

    public func report(_ reason: ReportReason, label: String? = nil) async {
        await perform(decided, label: label) {
            try Endpoints.report(ReportBody(entityType: .profile, entityId: self.userID, reason: reason, details: nil))
        }
    }

    private func perform(_ next: Relation?, label: String?, request: () throws -> APIRequest) async {
        let previous = decided
        decided = next
        do {
            try await context.writer.enqueue(try request(), label: label)
        } catch {
            decided = previous
            writeError = error.socialAPIError
        }
    }
}

/// « Qui voit mon profil » : le choix, enregistré tout de suite, et ce que chacun voit.
@MainActor
@Observable
public final class ProfileVisibilityModel {
    public private(set) var summary: Loadable<FriendActivitySummary> = .idle
    public private(set) var visibility: SocialVisibility
    public private(set) var isSaving = false
    public var writeError: APIError?

    private let userID: String?
    private let context: FadioContext

    public init(userID: String?, visibility: SocialVisibility?, context: FadioContext) {
        self.userID = userID
        self.visibility = visibility ?? .friends
        self.context = context
    }

    public func load() async {
        guard let userID else { return }
        let previous = summary
        summary.startLoading()
        summary = await context.reader.load(Endpoints.friendActivitySummary(userId: userID), previous: previous)
    }

    public func preview(as viewer: SocialViewer) -> SocialProfileSnapshot? {
        summary.value.map { SocialProfileSnapshot($0).seen(by: viewer, visibility: visibility) }
    }

    /// Vrai si le choix est enregistré. Un refus remet l'ancien choix : l'écran ne ment jamais sur qui voit quoi.
    public func choose(_ next: SocialVisibility) async -> Bool {
        guard next != visibility, !isSaving else { return false }
        let previous = visibility
        visibility = next
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await context.reader.sendLive(Endpoints.updateMe(ProfilePatch(socialVisibility: next)))
            return true
        } catch {
            visibility = previous
            writeError = error.socialAPIError
            return false
        }
    }
}
