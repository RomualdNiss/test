import Foundation
import UserNotifications
import FadioFeatures

/// La notification de fin de repos : son, série suivante, et deux boutons utilisables sans déverrouiller
/// (« Série faite », « +30 s »). L'autorisation est demandée au premier repos, jamais au lancement.
@MainActor
final class RestNotifier {
    nonisolated static let category = "workout.rest"
    nonisolated static let setIDKey = "setID"
    private static let identifier = (Bundle.main.bundleIdentifier ?? "fadio") + "-rest"
    private var scheduledEnd: Date?

    /// Les boutons de la notification.
    enum Action: String, CaseIterable {
        case completeSet = "rest-complete-set"
        case addRest = "rest-add-time"
    }

    /// Déclare les boutons au système (au lancement, même en arrière-plan).
    static func registerCategory() {
        let actions = [
            UNNotificationAction(identifier: Action.completeSet.rawValue, title: String(localized: "surfaces.activity.completeSet"),
                                 options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark")),
            UNNotificationAction(identifier: Action.addRest.rawValue, title: String(localized: "surfaces.activity.addRest"),
                                 options: [], icon: UNNotificationActionIcon(systemImageName: "plus")),
        ]
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [], options: []),
        ])
    }

    /// `next` : la série à annoncer ; `round` : « Tour 2 sur 4 » dans un superset ; `setID` : la série que
    /// validera « Série faite ».
    func sync(rest: RestTimer?, next: String?, round: String?, setID: String?) {
        guard let rest, rest.endsAt > .now else {
            cancel()
            return
        }
        guard rest.endsAt != scheduledEnd else { return }
        scheduledEnd = rest.endsAt
        let endsAt = rest.endsAt
        let content = UNMutableNotificationContent()
        content.title = String(localized: "workout.rest.notification.title")
        content.subtitle = round ?? ""
        content.body = next ?? ""
        content.sound = .default
        content.categoryIdentifier = Self.category
        // Peut passer un mode Concentration si l'utilisateur l'autorise pour Fadio.
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1
        if let setID { content.userInfo = [Self.setIDKey: setID] }
        Task {
            let center = UNUserNotificationCenter.current()
            center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            // Pendant la demande d'autorisation, le repos a pu être passé, raccourci ou fini : on ne programme
            // que s'il est toujours celui-là et pas encore terminé.
            guard scheduledEnd == endsAt else { return }
            let delay = endsAt.timeIntervalSinceNow
            guard delay > 0.5 else { return }
            let request = UNNotificationRequest(identifier: Self.identifier, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
            try? await center.add(request)
        }
    }

    func cancel() {
        guard let end = scheduledEnd else { return }
        scheduledEnd = nil
        // Le repos vient de finir tout seul : la notification est en train de sonner, on la laisse.
        guard end.timeIntervalSinceNow > 0.5 else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    /// La séance est finie : plus rien à annoncer, ni à l'écran.
    func clear() {
        scheduledEnd = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }
}

/// Reçoit les notifications de l'app : affichage au premier plan et boutons.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationResponder()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let isRest = notification.request.content.categoryIdentifier == RestNotifier.category
        Task { @MainActor in
            guard isRest else { return completionHandler([.banner, .list, .sound]) }
            // La séance est à l'écran : le compte à rebours suffit, avec le son. Réduite, on affiche la bannière.
            let router = AppModel.current?.router
            let isOnScreen = router?.liveWorkout != nil && router?.isLiveWorkoutMinimized == false
            completionHandler(isOnScreen ? [.sound] : [.banner, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let isRest = content.categoryIdentifier == RestNotifier.category
        let isFasting = content.categoryIdentifier == FastingCenter.notificationCategory
        let setID = content.userInfo[RestNotifier.setIDKey] as? String
        let identifier = response.actionIdentifier
        Task { @MainActor in
            defer { completionHandler() }
            if isFasting, identifier == UNNotificationDefaultActionIdentifier {
                SurfaceInbox.shared.receive(.screen(.fasting))
            }
            guard isRest else { return }
            if let action = RestNotifier.Action(rawValue: identifier) {
                // L'app a pu être lancée en arrière-plan par ce bouton : on relit d'abord la séance gardée.
                await SurfaceActions.prepareWorkout()
                await WorkoutCenter.shared.perform(action, forSet: setID)
            } else if identifier == UNNotificationDefaultActionIdentifier {
                SurfaceInbox.shared.receive(.resumeWorkout)
            }
        }
    }
}
