import Foundation
import Observation

/// L'onglet Toi : chaque bloc se charge seul (une panne d'un bloc n'empêche pas les autres).
@MainActor
@Observable
public final class YouHomeModel {
    public private(set) var profile: Loadable<UserProfile> = .idle
    public private(set) var gamification: Loadable<GamificationSummary> = .idle
    public private(set) var unlocks: Loadable<[BadgeUnlock]> = .idle
    public private(set) var objectives: Loadable<[PerformanceObjective]> = .idle
    public private(set) var friends: Loadable<[PersonRow]> = .idle
    public private(set) var weight: Loadable<[WeightPoint]> = .idle
    public private(set) var weeklyWorkouts: Loadable<[WeekCount]> = .idle
    public private(set) var unreadNotifications = 0

    public static let weightDays = 90
    public static let workoutWeeks = 12
    /// Au-delà, l'écran affiche « 50+ ».
    public static let unreadCap = 50

    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    /// Vrai si tout ce qui est montré vient du cache (hors ligne).
    public var isStale: Bool {
        [profile.isStale, gamification.isStale, weight.isStale, weeklyWorkouts.isStale].contains(true)
    }

    /// Vrai si rien n'a pu être lu (ni réseau, ni cache) : l'écran montre l'erreur pleine page.
    public var firstError: APIError? {
        guard profile.value == nil, gamification.value == nil, weight.value == nil else { return nil }
        return profile.error ?? gamification.error
    }

    public func load() async {
        let reader = context.reader
        let today = context.today
        let weekStart = context.weekStart(containing: today).adding(days: -7 * (Self.workoutWeeks - 1))
        let ctx = context
        profile.startLoading()
        gamification.startLoading()
        unlocks.startLoading()
        objectives.startLoading()
        friends.startLoading()
        weight.startLoading()
        weeklyWorkouts.startLoading()

        let previousProfile = profile
        let previousGamification = gamification
        async let p = reader.load(Endpoints.me(), previous: previousProfile)
        async let g = reader.load(Endpoints.gamificationSummary(), previous: previousGamification)
        async let u: Loadable<LooseList<BadgeUnlock>> = reader.load(Endpoints.recentUnlocks(days: 30, limit: 6), previous: .idle)
        async let o: Loadable<LooseList<PerformanceObjective>> = reader.load(Endpoints.objectives(), previous: .idle)
        async let f: Loadable<LooseList<Friend>> = reader.load(Endpoints.friends(), previous: .idle)
        async let w: Loadable<LenientList<DayEntry>> = reader.load(Endpoints.entries(from: today.adding(days: -(Self.weightDays - 1)), to: today), previous: .idle)
        async let s: Loadable<WorkoutSessionPage> = reader.load(
            Endpoints.workoutSessions(WorkoutSessionQuery(view: .summary, status: .completed, from: weekStart, to: today, limit: WorkoutSessionQuery.maximumLimit)),
            previous: .idle)
        async let n: Loadable<LooseList<SocialNotification>> = reader.load(Endpoints.socialNotifications(unreadOnly: true, limit: Self.unreadCap), previous: .idle)

        profile = await p
        gamification = await g
        unlocks = keep(await u, as: \.items, previous: unlocks)
        objectives = keep(await o, as: \.items, previous: objectives)
        friends = keep(await f, as: { $0.items.map { PersonRow($0.user) } }, previous: friends)
        weight = keep(await w, as: { WeightSeries.points(from: $0.items) }, previous: weight)
        weeklyWorkouts = keep(await s, as: { WeeklyWorkouts.counts($0.sessions, weeks: Self.workoutWeeks, context: ctx) }, previous: weeklyWorkouts)
        if let unread = await n.value {
            unreadNotifications = unread.items.filter { !$0.isRead }.count
        }
    }

    /// Les objectifs en cours (non atteints), pour l'aperçu.
    public var activeObjectives: [PerformanceObjective] {
        (objectives.value ?? []).filter { !$0.isCompleted }
    }

    /// La plus longue série en cours parmi celles que le serveur donne.
    public var mainStreak: GamificationSummary.Streak? {
        gamification.value?.streaks.filter { ($0.current ?? 0) > 0 }.max { ($0.current ?? 0) < ($1.current ?? 0) }
    }

    private func keep<Raw, Value>(_ loaded: Loadable<Raw>, as transform: (Raw) -> Value, previous: Loadable<Value>) -> Loadable<Value> {
        switch loaded {
        case .loaded(let raw, let stale): return .loaded(transform(raw), isStale: stale)
        case .failed(let error, _): return .failed(error, previous: previous.value)
        case .idle: return .idle
        case .loading: return .loading(previous: previous.value)
        }
    }
}
