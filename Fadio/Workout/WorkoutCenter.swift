import SwiftUI
import UIKit
import ActivityKit
import UserNotifications
import FadioFeatures
import Supabase

/// Les objets du domaine Séance, partagés par toutes ses vues (y compris celles en plein écran),
/// créés pour le compte connecté.
@MainActor
@Observable
final class WorkoutCenter {
    static let shared = WorkoutCenter()

    private(set) var engine: LiveWorkoutModel?
    private(set) var catalog: ExerciseCatalogModel?
    /// Une séance retrouvée sur disque au lancement : on propose de la reprendre.
    var pendingResume: LiveWorkoutState?
    private(set) var userID: String?

    private let activity = WorkoutActivityController()
    private let notifier = RestNotifier()

    static let defaultRestKey = "workoutDefaultRestSec"

    /// Identifiant serveur d'un objet créé hors ligne, une fois la file passée.
    let resolver = ClosureLocalIDResolver { local in await WorkoutCenter.serverID(for: local) }

    private static func serverID(for local: LocalID) async -> String? {
        await AppModel.current?.queue?.serverID(for: local)
    }

    /// Crée (ou garde) les objets du compte connecté ; les oublie à la déconnexion.
    func configure(model: AppModel) async {
        guard model.phase == .ready, let context = model.context else {
            if model.phase == .signedOut { teardown() }
            return
        }
        // Mode démo : aucun compte Supabase, l'identifiant de démo suffit (catalogue, séance locale).
        let id: String
        if model.isDemo {
            id = "demo"
        } else {
            guard let session = try? await model.supabase.auth.session else { return }
            id = session.user.id.uuidString
        }
        if id == userID, engine != nil { return }
        teardown()
        userID = id

        let folder = URL.applicationSupportDirectory.appending(path: "Fadio", directoryHint: .isDirectory)
        let engine = LiveWorkoutModel(context: context,
                                      store: FileLiveWorkoutStore(url: folder.appending(path: "workout-live-\(id).json")),
                                      resolver: resolver,
                                      deviceId: UIDevice.current.identifierForVendor?.uuidString)
        let savedRest = UserDefaults.standard.double(forKey: Self.defaultRestKey)
        if savedRest > 0 { engine.defaultRestSec = savedRest }
        engine.onChange = { [weak self] state in self?.stateChanged(state) }
        catalog = ExerciseCatalogModel(context: context,
                                       persistence: FileExerciseCatalogPersistence(url: folder.appending(path: "exercises-\(id).json")))
        self.engine = engine
        WorkoutActivityBridge.handler = { [weak self] action in await self?.perform(action) }
        if engine.restore(), model.router.liveWorkout == nil {
            pendingResume = engine.state
        }
    }

    func setDefaultRest(_ seconds: Double) {
        UserDefaults.standard.set(seconds, forKey: Self.defaultRestKey)
        engine?.defaultRestSec = seconds
    }

    private func teardown() {
        engine = nil
        catalog = nil
        userID = nil
        pendingResume = nil
        activity.end()
        notifier.cancel()
        WorkoutActivityBridge.handler = nil
    }

    /// Les boutons de la Live Activity et des widgets.
    func perform(_ action: WorkoutActivityAction) async {
        guard let engine else { return }
        switch action {
        case .completeSet: await engine.completeCurrentSet()
        case .addRest: engine.addRest(30)
        case .skipRest: engine.skipRest()
        case .togglePause: await engine.togglePause()
        }
    }

    private func stateChanged(_ state: LiveWorkoutState?) {
        guard let state else {
            activity.end()
            notifier.cancel()
            return
        }
        let current = state.position.map { state.exercises[$0.exerciseIndex] }
        let setNumber = state.position.map { $0.setIndex + 1 }
        let set = state.position.map { state.exercises[$0.exerciseIndex].sets[$0.setIndex] }
        let title = current?.name ?? state.name ?? String(localized: "workout.defaultName")
        var detail = String(localized: "workout.activity.allDone")
        if let current, let setNumber, let set {
            detail = String(localized: "workout.activity.detail \(setNumber) \(current.sets.count) \(WorkoutText.setLine(set))")
        }
        let content = WorkoutActivityAttributes.ContentState(
            title: title, detail: detail, restEndsAt: state.isPaused ? nil : state.rest?.endsAt,
            completedSets: state.completedSets, totalSets: state.totalSets, isPaused: state.isPaused)
        activity.update(sessionName: state.name ?? String(localized: "workout.defaultName"), startedAt: state.startedAt, content: content)
        notifier.sync(rest: state.isPaused ? nil : state.rest,
                      next: current.map { item in "\(item.name) · \(set.map { WorkoutText.setLine($0) } ?? "")" })
    }
}

/// La Live Activity de la séance (îlot dynamique, écran verrouillé). Son affichage est dans l'extension.
@MainActor
final class WorkoutActivityController {
    private var activity: ActivityKit.Activity<WorkoutActivityAttributes>?
    private var last: WorkoutActivityAttributes.ContentState?

    func update(sessionName: String, startedAt: Date, content: WorkoutActivityAttributes.ContentState) {
        if activity == nil {
            // Reprise après un redémarrage : on retrouve l'activité de CETTE séance ; une autre (séance
            // précédente mal fermée) est terminée pour ne pas afficher deux séances.
            for running in ActivityKit.Activity<WorkoutActivityAttributes>.activities {
                if running.attributes.startedAt == startedAt, running.activityState == .active, activity == nil {
                    activity = running
                } else {
                    Task { await running.end(nil, dismissalPolicy: .immediate) }
                }
            }
        }
        if let activity {
            guard content != last else { return }
            last = content
            // Périmée à la fin du repos : iOS redessine l'activité sans le repos, même si l'app est suspendue.
            Task { await activity.update(ActivityContent(state: content, staleDate: content.restEndsAt)) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = WorkoutActivityAttributes(sessionName: sessionName, startedAt: startedAt)
        activity = try? ActivityKit.Activity<WorkoutActivityAttributes>.request(attributes: attributes, content: ActivityContent(state: content, staleDate: content.restEndsAt), pushType: nil)
        last = content
    }

    func end() {
        let running = ActivityKit.Activity<WorkoutActivityAttributes>.activities
        activity = nil
        last = nil
        for item in running {
            Task { await item.end(nil, dismissalPolicy: .immediate) }
        }
    }
}

/// La notification de fin de repos (quand l'app n'est pas à l'écran). L'autorisation est demandée
/// au premier repos, jamais au lancement.
@MainActor
final class RestNotifier {
    private static let identifier = (Bundle.main.bundleIdentifier ?? "fadio") + "-rest"
    private var scheduledEnd: Date?

    func sync(rest: RestTimer?, next: String?) {
        guard let rest, rest.endsAt > .now else {
            cancel()
            return
        }
        guard rest.endsAt != scheduledEnd else { return }
        scheduledEnd = rest.endsAt
        let endsAt = rest.endsAt
        let title = String(localized: "workout.rest.notification.title")
        let body = next ?? ""
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            // Pendant la demande d'autorisation, le repos a pu être passé, raccourci ou fini : on ne programme
            // que s'il est toujours celui-là et pas encore terminé.
            guard scheduledEnd == endsAt else { return }
            let delay = endsAt.timeIntervalSinceNow
            guard delay > 0.5 else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: Self.identifier, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
            try? await center.add(request)
        }
    }

    func cancel() {
        guard scheduledEnd != nil else { return }
        scheduledEnd = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }
}
