import ActivityKit
import Foundation
import UserNotifications
import WidgetKit
import FadioFeatures

/// Montre le jeûne en dehors de l'app : widget, écran verrouillé, Dynamic Island, notification de fin.
/// Le jeûne lui-même vit dans `NutritionMemory` (sur cet iPhone, puis dans le compte).
@MainActor
final class FastingCenter {
    static let shared = FastingCenter()

    nonisolated static let notificationCategory = "fasting"
    private static let notificationID = (Bundle.main.bundleIdentifier ?? "fadio") + "-fasting"

    /// Celle des écrans, quand l'app est ouverte.
    private weak var shown: NutritionMemory?
    /// Celle créée pour un bouton ou Siri, app sans écran.
    private var background: NutritionMemory?
    private var ending: Task<Void, Never>?

    func attach(_ memory: NutritionMemory) {
        shown = memory
        background = nil
        observe(memory)
        // Appelé pendant le dessin de la racine : le reste attend la fin de ce passage.
        Task { self.refresh() }
    }

    /// Déconnexion : plus rien du compte à l'écran.
    func detach() {
        shown?.onFastingChange = nil
        shown = nil
        background = nil
        endActivities()
        cancelNotification()
        if let directory = FadioShared.containerURL { FastingWidgetSnapshot.file(in: directory).clear() }
    }

    // MARK: Boutons et Siri

    func start() async throws -> FastingStart {
        let memory = try await currentMemory()
        if let session = memory.fasting { return FastingStart(session: session, wasRunning: true) }
        memory.startFast(at: .now)
        guard let session = memory.fasting else { throw SurfaceIntentError.unavailable }
        return FastingStart(session: session, wasRunning: false)
    }

    func end() async throws {
        let memory = try await currentMemory()
        memory.endFast(at: .now)
        // Un widget pas encore redessiné peut montrer un jeûne déjà terminé : on nettoie dans tous les cas.
        update(memory, isNew: false)
        await ending?.value
    }

    private func currentMemory() async throws -> NutritionMemory {
        if let known = shown ?? background { return known }
        let (model, _) = try await SurfaceActions.readyContext(accountOnly: true)
        guard let accountID = model.userID else { throw SurfaceIntentError.signedOut }
        // Pendant l'attente, l'écran a pu s'ouvrir.
        if let known = shown ?? background { return known }
        let created = NutritionMemory(store: UserDefaultsNutritionStore(defaults: .standard, accountID: accountID))
        background = created
        observe(created)
        return created
    }

    private func observe(_ memory: NutritionMemory) {
        memory.onFastingChange = { [weak self, weak memory] in
            guard let self, let memory else { return }
            self.update(memory, isNew: true)
        }
    }

    // MARK: Affichage

    /// Au retour dans l'app : le widget à jour, et plus d'activité d'un jeûne fini.
    func refresh() {
        guard let memory = shown ?? background else { return }
        update(memory, isNew: false)
    }

    /// `isNew` : le jeûne vient de commencer ou de changer. Sinon on ne relance rien : une activité que la
    /// personne a retirée de l'écran verrouillé ne doit pas revenir.
    private func update(_ memory: NutritionMemory, isNew: Bool) {
        let session = memory.fasting
        if let directory = FadioShared.containerURL,
           (try? FastingWidgetSnapshot.file(in: directory).save(.init(session: session, plan: memory.fastingPlan))) == true {
            WidgetCenter.shared.reloadTimelines(ofKind: FadioShared.WidgetKind.fasting)
        }
        guard let session else {
            endActivities()
            cancelNotification()
            return
        }
        if isNew {
            endActivities()
            startActivities(session)
            notifyEnd(of: session)
        } else {
            // La première activité s'arrête au bout de 8 heures : on retire sa carte figée.
            // L'heure peut revenir arrondie d'iOS : on compare à la seconde près.
            endActivities {
                let state = $0.content.state
                return state.plan != session.plan || abs(state.start.timeIntervalSince(session.start)) >= 1 || $0.activityState == .ended
            }
        }
    }

    private func startActivities(_ session: FastingSession) {
        let now = Date.now
        guard ActivityAuthorizationInfo().areActivitiesEnabled, FastingActivityPlan.shouldStart(session, now: now) else { return }
        // Périmée à l'heure visée : iOS redessine alors « objectif atteint », même app fermée.
        let content = ActivityContent(state: session, staleDate: session.targetEnd)
        _ = try? ActivityKit.Activity<FastingActivityAttributes>.request(attributes: FastingActivityAttributes(), content: content, pushType: nil)
        guard let start = FastingActivityPlan.finalStart(session, now: now) else { return }
        let alert = AlertConfiguration(title: "surfaces.fasting.alert.title", body: "surfaces.fasting.alert.body", sound: .default)
        _ = try? ActivityKit.Activity<FastingActivityAttributes>.request(
            attributes: FastingActivityAttributes(), content: content, pushType: nil, style: .standard, alertConfiguration: alert, start: start)
    }

    private func endActivities(where shouldEnd: (ActivityKit.Activity<FastingActivityAttributes>) -> Bool = { _ in true }) {
        let old = ActivityKit.Activity<FastingActivityAttributes>.activities.filter(shouldEnd)
        guard !old.isEmpty else { return }
        ending = Task {
            for activity in old { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: Notification

    /// L'interrupteur général des notifications a changé pendant un jeûne.
    func notificationsChanged() {
        guard let session = (shown ?? background)?.fasting else { return }
        notifyEnd(of: session)
    }

    private func notifyEnd(of session: FastingSession) {
        cancelNotification()
        guard session.targetEnd.timeIntervalSinceNow > 1, DeviceProfileModel.current().notificationsOn else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "surfaces.fasting.reached")
        content.body = String(localized: "surfaces.fasting.notification.body \(Int(session.plan.fastingHours))")
        content.sound = .default
        content.categoryIdentifier = Self.notificationCategory
        Task {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            // Pendant la demande, le jeûne a pu être terminé ou déplacé.
            guard (shown ?? background)?.fasting == session, DeviceProfileModel.current().notificationsOn else { return }
            let delay = session.targetEnd.timeIntervalSinceNow
            guard delay > 1 else { return }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
        }
    }

    private func cancelNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }
}
