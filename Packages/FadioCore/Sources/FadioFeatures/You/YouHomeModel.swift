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
    public private(set) var weight: Loadable<[ProfileWeightPoint]> = .idle
    public private(set) var weeklyWorkouts: Loadable<[WeekCount]> = .idle
    public private(set) var unreadNotifications = 0
    /// Nombre de records personnels (`/workouts/prs`), pour l'identité sportive.
    public private(set) var records: Loadable<Int> = .idle
    /// Les journées lues pour le poids (90 jours) : série, mensurations.
    public private(set) var entries: [DayEntry] = []
    /// Les jours où une séance a été terminée (12 dernières semaines).
    public private(set) var workoutDays: Set<DayKey> = []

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
        records.startLoading()

        let previousProfile = profile
        let previousGamification = gamification
        // Lectures l'une après l'autre : en `async let`, le runtime de concurrence de Swift 6.0 sous Linux plante
        // sur ce chargement (« freed pointer was not the last allocation »). Le cache hors ligne répond vite.
        let entriesRequest = Endpoints.entries(from: today.adding(days: -(Self.weightDays - 1)), to: today)
        let sessionsRequest = Endpoints.workoutSessions(WorkoutSessionQuery(view: .summary, status: .completed, from: weekStart, to: today,
                                                                            limit: WorkoutSessionQuery.maximumLimit))
        let loadedProfile: Loadable<UserProfile> = await reader.load(Endpoints.me(), previous: previousProfile)
        let loadedGamification: Loadable<GamificationSummary> = await reader.load(Endpoints.gamificationSummary(), previous: previousGamification)
        let loadedUnlocks: Loadable<LooseList<BadgeUnlock>> = await reader.load(Endpoints.recentUnlocks(days: 30, limit: 50), previous: .idle)
        let loadedObjectives: Loadable<LooseList<PerformanceObjective>> = await reader.load(Endpoints.objectives(), previous: .idle)
        let loadedFriends: Loadable<LooseList<Friend>> = await reader.load(Endpoints.friends(), previous: .idle)
        let loadedEntries: Loadable<LenientList<DayEntry>> = await reader.load(entriesRequest, previous: .idle)
        let loadedSessions: Loadable<WorkoutSessionPage> = await reader.load(sessionsRequest, previous: .idle)
        let loadedNotifications: Loadable<LooseList<SocialNotification>> =
            await reader.load(Endpoints.socialNotifications(unreadOnly: true, limit: Self.unreadCap), previous: .idle)
        let loadedRecords: Loadable<PersonalRecordList> = await reader.load(Endpoints.personalRecords(limit: Self.recordLimit), previous: .idle)

        profile = loadedProfile
        gamification = loadedGamification
        unlocks = keep(loadedUnlocks, as: \.items, previous: unlocks)
        objectives = keep(loadedObjectives, as: \.items, previous: objectives)
        friends = keep(loadedFriends, as: { $0.items.map { PersonRow($0.user) } }, previous: friends)
        if let list = loadedEntries.value { entries = list.items }
        weight = keep(loadedEntries, as: { WeightSeries.points(from: $0.items) }, previous: weight)
        if let page = loadedSessions.value { workoutDays = Set(WorkoutDays.byDay(page.sessions, context: ctx).keys) }
        weeklyWorkouts = keep(loadedSessions, as: { WeeklyWorkouts.counts($0.sessions, weeks: Self.workoutWeeks, context: ctx) }, previous: weeklyWorkouts)
        if let unread = loadedNotifications.value {
            unreadNotifications = unread.items.filter { !$0.isRead }.count
        }
        records = keep(loadedRecords, as: { $0.records.count }, previous: records)
    }

    /// Au-delà, l'écran affiche « 200+ ».
    public static let recordLimit = 200

    /// Le calendrier de série (semaine passée et semaine en cours).
    public var streakDays: [StreakDay] {
        let today = context.today
        return StreakCalendar.days(entries: entries, workoutDays: workoutDays, today: today,
                                   weekStart: context.weekStart(containing: today),
                                   jokerDay: mainStreak.flatMap { StreakJoker.savedDay($0, timeZone: context.timeZone()) })
    }

    /// Où en est le joker de la série affichée.
    public var streakJoker: StreakJoker? {
        guard let summary = gamification.value, !gamification.isStale else { return nil }
        let today = context.today
        if let main = mainStreak { return StreakJoker.of(main, today: today) }
        return summary.streaks.contains { ($0.current ?? 0) > 1 && StreakJoker.of($0, today: today) == .lost } ? .lost : nil
    }

    /// La tendance du poids (moyenne sur 7 jours, écart sur 30 jours).
    public var weightTrend: WeightTrendSummary? {
        weight.value.flatMap { ProfileWeightTrend.summary($0, today: context.today) }
    }

    /// Les 30 derniers jours de pesées, pour la courbe du profil.
    public var recentWeight: [ProfileWeightPoint] {
        let start = context.today.adding(days: -29)
        return (weight.value ?? []).filter { $0.day >= start }
    }

    /// Les mensurations de la période (dernière valeur, écart).
    public var measurements: [MeasurementChange] { Measurements.changes(entries) }

    /// Toutes les séances terminées depuis le début, comptées par le serveur (la liste, elle, s'arrête à 12 semaines).
    public var totalWorkoutCount: Int? { gamification.value?.lifetime?.workoutsCompleted }

    /// Les déblocages du profil : les plus récents, un même objectif atteint plusieurs fois n'étant montré qu'une fois.
    public var recentUnlocks: [UnlockGroup] { Array(UnlockGroup.grouping(unlocks.value ?? []).prefix(Self.unlockLimit)) }
    static let unlockLimit = 6

    /// Les objectifs en cours (non atteints), pour l'aperçu.
    public var activeObjectives: [PerformanceObjective] {
        (objectives.value ?? []).filter { !$0.isCompleted }
    }

    /// La plus longue série en cours parmi celles que le serveur donne.
    public var mainStreak: GamificationSummary.Streak? {
        let today = context.today
        // Hors ligne, la date connue peut être en retard : on ne déclare rien perdu.
        let checksLost = !gamification.isStale
        return gamification.value?.streaks
            .filter { ($0.current ?? 0) > 0 && !(checksLost && StreakJoker.of($0, today: today) == .lost) }
            .max { ($0.current ?? 0) < ($1.current ?? 0) }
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
