import Foundation
import UIKit
import UserNotifications
import FadioFeatures

/// Les notifications d'une séance en cours, programmées par l'iPhone lui-même (elles arrivent sans réseau) :
/// - fin du repos, avec la série suivante et deux boutons (« Série faite », « +30 s ») ;
/// - série suivante toujours pas faite, trois minutes plus tard ;
/// - objectif de temps d'un cardio atteint (retirée si on termine avant) ;
/// - séance qui tourne depuis longtemps sans un geste.
/// L'autorisation est demandée au premier repos, jamais au lancement.
@MainActor
final class RestNotifier {
    /// Repos fini : « Série faite » et « +30 s ».
    nonisolated static let category = "workout.rest"
    /// Série qui attend : « Série faite » seulement.
    nonisolated static let nextSetCategory = "workout-next-set"
    nonisolated static let idleCategory = "workout-idle"
    nonisolated static let goalCategory = "workout-goal"
    nonisolated static let categories: Set<String> = [category, nextSetCategory, idleCategory, goalCategory]
    nonisolated static let setIDKey = "setID"

    private static let prefix = Bundle.main.bundleIdentifier ?? "fadio"
    private static let restID = prefix + "-rest"
    private static let nextSetID = prefix + "-next-set"
    private static let idleID = prefix + "-idle"
    private static let goalID = prefix + "-goal"

    private var announced: AnnouncedRest?
    /// Le dernier état demandé : une programmation plus ancienne, encore en attente, s'arrête d'elle-même.
    private var generation = 0
    private var scheduling: Task<Void, Never>?

    /// Les boutons de la notification.
    enum Action: String, CaseIterable {
        case completeSet = "rest-complete-set"
        case addRest = "rest-add-time"
    }

    /// Déclare les boutons au système (au lancement, même en arrière-plan).
    static func registerCategory() {
        let complete = UNNotificationAction(identifier: Action.completeSet.rawValue, title: String(localized: "surfaces.activity.completeSet"),
                                            options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark"))
        let more = UNNotificationAction(identifier: Action.addRest.rawValue, title: String(localized: "surfaces.activity.addRest"),
                                        options: [], icon: UNNotificationActionIcon(systemImageName: "plus"))
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [complete, more], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: nextSetCategory, actions: [complete], intentIdentifiers: [], options: []),
        ])
    }

    /// Ce que les notifications annoncent.
    struct Announcement {
        /// La série suivante (« Développé couché · 80 kg × 8 ») ; nil si tout est fait.
        var next: String?
        /// « Tour 2 sur 4 » dans un superset.
        var round: String?
        /// La série que validera « Série faite ».
        var setID: String?
        /// Une série sans charge ni répétitions (course, gainage) : elle peut durer, on ne la relance pas.
        var isTimed: Bool
        /// Le nom de l'exercice, pour l'objectif d'un cardio.
        var activity: String?
    }

    func sync(rest: RestTimer?, isPaused: Bool, announcement: Announcement, cardio: CardioTimer?, preferences: WorkoutAlertPreferences) {
        let now = Date.now
        let plan = WorkoutAlertPlan(rest: rest, setID: announcement.setID, isTimed: announcement.isTimed, isPaused: isPaused,
                                    previous: announced, cardio: cardio, preferences: preferences, now: now)
        // Le repos vient de finir tout seul : sa notification est en train de sonner, on ne la retire pas.
        let isRinging = announced.map { abs($0.endsAt.timeIntervalSince(now)) <= 0.5 } ?? false
        let isResting = rest.map { $0.endsAt > now } == true && !isPaused
        if isResting, let rest {
            announced = AnnouncedRest(endsAt: rest.endsAt, setID: announcement.setID)
        } else if plan.nextSet == nil {
            announced = nil
        }

        var drafts: [Draft] = []
        if let date = plan.restEnd {
            let body = announcement.next.map { String(localized: "workout.rest.notification.body \($0)") } ?? ""
            drafts.append(Draft(id: Self.restID, date: date, title: String(localized: "workout.rest.notification.title"),
                                subtitle: announcement.round, body: body, category: Self.category, setID: announcement.setID))
        }
        if let date = plan.nextSet {
            drafts.append(Draft(id: Self.nextSetID, date: date, title: String(localized: "workout.nextSet.notification.title"),
                                subtitle: announcement.round, body: announcement.next ?? "", category: Self.nextSetCategory,
                                setID: announcement.setID))
        }
        if let date = plan.idle {
            drafts.append(Draft(id: Self.idleID, date: date, title: String(localized: "workout.idle.notification.title"), subtitle: nil,
                                body: String(localized: "workout.idle.notification.body"), category: Self.idleCategory, setID: nil))
        }
        if let date = plan.goal, let goal = cardio?.goalSec {
            let line = String(localized: "workout.goal.notification.body \(WorkoutText.clock(goal)) \(announcement.activity ?? String(localized: "workout.category.cardio"))")
            drafts.append(Draft(id: Self.goalID, date: date, title: String(localized: "workout.goal.notification.title"), subtitle: nil,
                                body: line, category: Self.goalCategory, setID: nil))
        }
        // L'objectif vient de sonner : on ne retire pas sa notification.
        let goalIsRinging = cardio?.goalDate.map { abs($0.timeIntervalSince(now)) <= 0.5 } ?? false
        let kept = Set(drafts.map(\.id))
        var stale = Self.identifiers.filter { !kept.contains($0) }
        if isRinging { stale.removeAll { $0 == Self.restID } }
        if goalIsRinging { stale.removeAll { $0 == Self.goalID } }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: stale)
        // Un nouveau repos commence : les annonces du précédent n'ont plus rien à dire.
        if isResting { center.removeDeliveredNotifications(withIdentifiers: Self.identifiers) }
        schedule(drafts, mayAsk: isResting || plan.goal != nil)
    }

    /// Attend que les notifications soient bien confiées à iOS : réveillée par un bouton de l'écran verrouillé,
    /// l'app peut être suspendue juste après.
    func settle() async { await scheduling?.value }

    /// La séance est finie (ou une autre personne se connecte) : plus rien à annoncer, ni à l'écran.
    func clear() {
        announced = nil
        generation += 1
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.identifiers)
        center.removeDeliveredNotifications(withIdentifiers: Self.identifiers)
    }

    // MARK: Programmation

    private static let identifiers = [restID, nextSetID, idleID, goalID]

    private struct Draft {
        let id: String
        let date: Date
        let title: String
        let subtitle: String?
        let body: String
        let category: String
        let setID: String?

        var content: UNMutableNotificationContent {
            let content = UNMutableNotificationContent()
            content.title = title
            content.subtitle = subtitle ?? ""
            content.body = body
            content.sound = .default
            content.categoryIdentifier = category
            content.threadIdentifier = "workout"
            // Peut passer un mode Concentration si l'utilisateur l'autorise pour Fadio.
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1
            if let setID { content.userInfo = [RestNotifier.setIDKey: setID] }
            return content
        }
    }

    private func schedule(_ drafts: [Draft], mayAsk: Bool) {
        generation += 1
        let mine = generation
        let previous = scheduling
        scheduling = Task {
            await previous?.value
            guard mine == generation else { return }
            let center = UNUserNotificationCenter.current()
            // En arrière-plan, iOS ne peut pas poser la question : elle attendra le prochain repos à l'écran.
            if mayAsk, UIApplication.shared.applicationState == .active,
               await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            for draft in drafts {
                // Pendant la demande d'autorisation, le repos a pu être passé, raccourci ou fini.
                guard mine == generation else { return }
                let delay = draft.date.timeIntervalSinceNow
                guard delay > 0.5 else { continue }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: draft.id, content: draft.content, trigger: trigger))
            }
            // Un geste est arrivé pendant l'ajout : le suivant a déjà retiré ce qui ne vaut plus, sauf ce qui vient d'entrer.
            if mine != generation { center.removePendingNotificationRequests(withIdentifiers: drafts.map(\.id)) }
        }
    }
}

/// Reçoit les notifications de l'app : affichage au premier plan et boutons.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationResponder()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let category = notification.request.content.categoryIdentifier
        Task { @MainActor in
            // Un envoi du serveur parti juste avant que tout soit coupé.
            guard DeviceProfileModel.current().notificationsOn else { return completionHandler([]) }
            guard RestNotifier.categories.contains(category) else { return completionHandler([.banner, .list, .sound]) }
            let router = AppModel.current?.router
            let isOnScreen = router?.liveWorkout != nil && router?.isLiveWorkoutMinimized == false
            // La fin du repos se montre toujours (le son seul ne s'entend pas en mode silencieux) ; le reste
            // n'apprend rien à quelqu'un qui a la séance sous les yeux.
            if category != RestNotifier.category, isOnScreen { return completionHandler([]) }
            completionHandler([.banner, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let isWorkout = RestNotifier.categories.contains(content.categoryIdentifier)
        let isFasting = content.categoryIdentifier == FastingCenter.notificationCategory
        let setID = content.userInfo[RestNotifier.setIDKey] as? String
        let identifier = response.actionIdentifier
        // Les rappels et les notifications du serveur disent quoi ouvrir ; un lien ne fait que naviguer.
        let link = NotificationLink.link(userInfo: content.userInfo)
        Task { @MainActor in
            defer { completionHandler() }
            if isFasting, identifier == UNNotificationDefaultActionIdentifier {
                SurfaceInbox.shared.receive(.screen(.fasting))
            }
            guard isWorkout else {
                if identifier == UNNotificationDefaultActionIdentifier, let link { SurfaceInbox.shared.receive(link) }
                return
            }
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
