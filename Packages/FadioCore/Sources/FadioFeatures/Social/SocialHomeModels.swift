import Foundation
import Observation

// L'en-tête de l'onglet Social et le classement détaillé (lot Social).

/// Une ligne de classement avec son rang affiché pour la mesure choisie.
public struct SocialRankedRow: Equatable, Identifiable, Sendable {
    public var rank: Int
    public var row: SocialLeaderboardRow
    public var score: Double?
    public var isMe: Bool
    public var id: String { row.id }

    public init(rank: Int, row: SocialLeaderboardRow, score: Double?, isMe: Bool) {
        self.rank = rank
        self.row = row
        self.score = score
        self.isMe = isMe
    }
}

/// L'écart avec la personne juste devant moi.
public struct SocialRankGap: Equatable, Sendable {
    public var ahead: SocialRankedRow
    public var gap: Double
}

public enum SocialRanking {
    /// Rangé par la valeur de la mesure (décroissante, ex æquo au même rang, l'XP départage l'ordre d'affichage) ;
    /// sans aucune valeur, le rang du serveur.
    public static func ranked(_ rows: [SocialLeaderboardRow], metric: SocialLeaderboardMetric,
                              currentUserID: String?) -> [SocialRankedRow] {
        func mine(_ row: SocialLeaderboardRow) -> Bool {
            row.isMe || (currentUserID != nil && row.user?.id == currentUserID)
        }
        if rows.allSatisfy({ $0.score(for: metric) == nil }) {
            let sorted = rows.enumerated().sorted { lhs, rhs in
                let a = lhs.element.rank ?? Int.max, b = rhs.element.rank ?? Int.max
                return a != b ? a < b : lhs.offset < rhs.offset
            }
            var result: [SocialRankedRow] = []
            for (index, pair) in sorted.enumerated() {
                let row = pair.element
                result.append(SocialRankedRow(rank: row.rank ?? index + 1, row: row, score: nil, isMe: mine(row)))
            }
            return result
        }
        let sorted = rows.enumerated().sorted { lhs, rhs in
            let a = lhs.element.score(for: metric) ?? -Double.infinity
            let b = rhs.element.score(for: metric) ?? -Double.infinity
            if a != b { return a > b }
            let xa = lhs.element.xp ?? 0, xb = rhs.element.xp ?? 0
            return xa != xb ? xa > xb : lhs.offset < rhs.offset
        }.map(\.element)
        var result: [SocialRankedRow] = []
        for (index, row) in sorted.enumerated() {
            let score = row.score(for: metric)
            if let previous = result.last, score != nil, previous.score == score {
                result.append(SocialRankedRow(rank: previous.rank, row: row, score: score, isMe: mine(row)))
            } else {
                result.append(SocialRankedRow(rank: index + 1, row: row, score: score, isMe: mine(row)))
            }
        }
        return result
    }

    /// Le podium dans l'ordre d'affichage : 2e, 1er, 3e (moins de trois personnes : dans l'ordre).
    public static func podium(_ ranked: [SocialRankedRow]) -> [SocialRankedRow] {
        let top = Array(ranked.prefix(3))
        guard top.count == 3 else { return top }
        return [top[1], top[0], top[2]]
    }

    /// Ceux qui ne sont pas sur le podium.
    public static func rest(_ ranked: [SocialRankedRow]) -> [SocialRankedRow] {
        Array(ranked.dropFirst(3))
    }

    /// Combien il me manque pour passer la personne juste devant (nil si je suis premier ou absent).
    public static func gapToNext(_ ranked: [SocialRankedRow]) -> SocialRankGap? {
        guard let index = ranked.firstIndex(where: \.isMe), let mine = ranked[index].score else { return nil }
        guard let ahead = ranked[..<index].last(where: { ($0.score ?? -Double.infinity) > mine }),
              let theirs = ahead.score else { return nil }
        return SocialRankGap(ahead: ahead, gap: theirs - mine)
    }
}

/// Le classement détaillé : une mesure (séances, pas, volume, série, XP, niveau), une période, un rang, un podium.
@MainActor
@Observable
public final class SocialLeaderboardModel {
    public private(set) var state: Loadable<[SocialRankedRow]> = .idle
    public var metric: SocialLeaderboardMetric = .xp
    /// Ne compte que pour les séances, les pas et le volume.
    public var period: SocialLeaderboardPeriod = .week
    /// Le serveur ne sait pas encore ranger cette mesure.
    public private(set) var isUnavailable = false

    private let context: FadioContext
    private let currentUserID: String?
    private var loadedMetric: SocialLeaderboardMetric?
    private var loadedPeriod: SocialLeaderboardPeriod?

    public init(context: FadioContext, currentUserID: String?) {
        self.context = context
        self.currentUserID = currentUserID
    }

    public var rows: [SocialRankedRow] { state.value ?? [] }

    public func load() async {
        let chosen = metric
        let days = period
        // Changer de mesure : les valeurs d'avant ne sont pas celles demandées.
        if loadedMetric != chosen || loadedPeriod != days { state = .idle }
        state.startLoading()
        let result: Loadable<SocialLeaderboardResponse> = await context.reader.load(
            Endpoints.leaderboard(metric: chosen.rawValue, days: chosen.hasPeriod ? days.rawValue : nil), previous: .idle)
        // Une réponse arrivée après un autre choix ne remplace pas la bonne.
        guard chosen == metric, days == period else { return }
        let me = currentUserID
        switch result {
        case .loaded(let response, let stale):
            loadedMetric = chosen
            loadedPeriod = days
            isUnavailable = !response.supports(chosen)
            let rows = isUnavailable ? [] : response.rows
            state = .loaded(SocialRanking.ranked(rows, metric: chosen, currentUserID: me), isStale: stale)
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }
}

/// L'en-tête de l'onglet : amis (ronds en haut), notifications non lues, séance à partager.
@MainActor
@Observable
public final class SocialHomeModel {
    public private(set) var friends: Loadable<[PersonRow]> = .idle
    public private(set) var unreadCount = 0
    public private(set) var recentSessions: [WorkoutSession] = []

    /// Au-delà, la pastille affiche « 9+ ».
    public static let unreadCap = 9

    private let context: FadioContext
    private let currentUserID: String?

    public init(context: FadioContext, currentUserID: String?) {
        self.context = context
        self.currentUserID = currentUserID
    }

    public var friendList: [PersonRow] { friends.value ?? [] }

    public func load() async {
        friends.startLoading()
        let reader = context.reader
        let today = context.today
        let previousFriends = friends.value
        async let friendsResult: Loadable<LooseList<Friend>> = reader.load(Endpoints.friends(), previous: .idle)
        async let unreadResult: Loadable<LooseList<SocialNotification>> = reader.load(
            Endpoints.socialNotifications(unreadOnly: true, limit: 50), previous: .idle)
        async let sessionsResult: Loadable<WorkoutSessionPage> = reader.load(
            Endpoints.workoutSessions(WorkoutSessionQuery(status: .completed, from: today.adding(days: -2), to: today, limit: 10)),
            previous: .idle)
        let (f, u, s) = await (friendsResult, unreadResult, sessionsResult)
        switch f {
        case .loaded(let list, let stale):
            friends = .loaded(list.items.map { PersonRow($0.user) }.sorted(by: FriendsState.byName), isStale: stale)
        case .failed(let error, _):
            friends = .failed(error, previous: previousFriends)
        default:
            break
        }
        if let list = u.value {
            unreadCount = list.items.filter { !$0.isRead }.count
        }
        recentSessions = s.value?.sessions ?? []
    }

    /// La séance à proposer au partage, compte tenu de ce que le fil montre déjà.
    public func shareCandidate(feed: [FeedItem]) -> WorkoutSession? {
        SocialSharePrompt.candidate(sessions: recentSessions, feed: feed, today: context.today)
    }

    /// Les amis qui ont publié aujourd'hui.
    public func activeToday(feed: [FeedItem]) -> Set<String> {
        SocialActivity.activeAuthorIDs(feed, since: context.today, context: context, excluding: currentUserID)
    }

    public func todayItem(of friend: PersonRow, feed: [FeedItem]) -> FeedItem? {
        SocialActivity.latestItem(by: friend.id, in: feed, since: context.today, context: context)
    }

    /// Une notification lue ailleurs : la pastille suit sans recharger.
    public func setUnread(_ count: Int) {
        unreadCount = max(0, count)
    }
}

/// La séance complète d'une publication (lecture seule, `GET /social/posts/:id/workout`).
@MainActor
@Observable
public final class SharedWorkoutDetailModel {
    public private(set) var state: Loadable<SharedWorkoutDetail> = .idle
    public let postID: String
    private let context: FadioContext

    public init(postID: String, context: FadioContext) {
        self.postID = postID
        self.context = context
    }

    public func load() async {
        let previous = state
        state.startLoading()
        state = await context.reader.load(Endpoints.postWorkout(postId: postID), previous: previous)
    }

    /// Les séries de travail d'un exercice (les échauffements à part, comme sur le web).
    public static func workingSets(_ exercise: SharedWorkoutDetail.Exercise) -> [SharedWorkoutDetail.WorkoutSet] {
        exercise.sets.filter { $0.setType?.lowercased() != WorkoutSetType.warmup.rawValue }
    }
}
