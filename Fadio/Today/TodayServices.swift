import SwiftUI
import Observation
import FadioFeatures

/// Les objets partagés du domaine Aujourd'hui, créés une fois par session connectée.
@MainActor
final class TodayServices {
    let memory: TodayMemory
    let today: TodayModel
    let bar: FadioBarModel
    let celebrations: CelebrationCenter
    /// L'ordre des widgets d'Aujourd'hui, gardé sur cet iPhone (par compte).
    let dashboard: DashboardModel
    /// Les 4 dernières semaines, les séances, les séries : poids, balance, sommeil.
    let history: TodayHistoryModel
    let search: GlobalSearchModel

    init(app: AppModel) {
        let context = app.context ?? FadioContext.stub()
        let store = UserDefaultsTodayStore(userID: app.userID)
        memory = TodayMemory(store: store)
        dashboard = DashboardModel(store: store)
        history = TodayHistoryModel(context: context)
        search = GlobalSearchModel(context: context)
        today = TodayModel(context: context, memory: memory)
        bar = FadioBarModel(today: today, router: app.router)
        celebrations = CelebrationCenter(context: context, memory: memory, router: app.router)
    }
}

/// Garde les services d'une session (créés au premier affichage, à partir de `AppModel`).
@MainActor
final class TodayServicesHolder {
    private var services: TodayServices?

    func services(for app: AppModel) -> TodayServices {
        if let services { return services }
        let created = TodayServices(app: app)
        services = created
        return created
    }
}

/// La mémoire du domaine dans UserDefaults (bilans vus, brouillons en attente, célébrations), par compte :
/// un autre compte sur le même iPhone ne doit ni hériter des brouillons ni recevoir une avalanche de célébrations.
final class UserDefaultsTodayStore: TodayMemoryStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    @MainActor
    init(userID: String? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Une valeur par défaut d'argument est évaluée hors du fil principal : on lit le compte ici.
        let account = userID ?? AppModel.current?.userID
        prefix = account.map { "today.\($0)." } ?? "today."
    }

    func strings(for key: String) -> [String] { defaults.stringArray(forKey: prefix + key) ?? [] }
    func set(_ values: [String], for key: String) { defaults.set(values, forKey: prefix + key) }
    func flag(_ key: String) -> Bool { defaults.bool(forKey: prefix + key) }
    func setFlag(_ value: Bool, for key: String) { defaults.set(value, forKey: prefix + key) }
}

/// Les déblocages récents à célébrer, un à la fois, jamais deux fois.
@MainActor
@Observable
final class CelebrationCenter {
    private(set) var unlocks: [String: BadgeUnlock] = [:]
    /// Les déblocages arrivés en même temps, fêtés avec celui-ci.
    private var others: [String: Int] = [:]
    @ObservationIgnored private let context: FadioContext
    @ObservationIgnored private let memory: TodayMemory
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private var isChecking = false

    init(context: FadioContext, memory: TodayMemory, router: AppRouter) {
        self.context = context
        self.memory = memory
        self.router = router
    }

    func unlock(id: String) -> BadgeUnlock? { unlocks[id] }
    func others(id: String) -> Int { others[id] ?? 0 }

    /// Regarde les déblocages récents ; présente la célébration si rien d'autre n'occupe l'écran.
    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        guard let fresh: Fresh<LooseList<BadgeUnlock>> = try? await context.reader.fetch(Endpoints.recentUnlocks(days: 7, limit: 20)),
              !fresh.isStale else { return }
        let pick = CelebrationPicker.next(unlocks: fresh.value.items, seen: memory.seenUnlockIDs,
                                          initialized: memory.celebrationsInitialized, now: context.now())
        guard let unlock = pick.celebrate else {
            memory.markCelebrated(pick.markSeen)
            return
        }
        guard router.sheet == nil, router.fullScreen == nil, router.expandedWorkout == nil else { return }
        memory.markCelebrated(pick.markSeen)
        unlocks[unlock.id] = unlock
        others[unlock.id] = pick.others
        router.present(.today(.celebration(id: unlock.id)))
    }
}
