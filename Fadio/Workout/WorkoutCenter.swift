import SwiftUI
import UIKit
import ActivityKit
import WidgetKit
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
    /// Le widget Séance à redessiner : les réglages rapprochés (−/+) n'en font qu'un.
    @ObservationIgnored private var widgetReload: Task<Void, Never>?

    static let defaultRestKey = "workoutDefaultRestSec"
    static let habitSortKey = "workoutExerciseSort"

    /// Identifiant serveur d'un objet créé hors ligne, une fois la file passée.
    let resolver = ClosureLocalIDResolver { local in await WorkoutCenter.serverID(for: local) }

    private static func serverID(for local: LocalID) async -> String? {
        await AppModel.current?.queue?.serverID(for: local)
    }

    /// Crée (ou garde) les objets du compte connecté ; les oublie à la déconnexion.
    func configure(model: AppModel) async {
        // Pendant le lancement, le compte suffit : un bouton de l'écran verrouillé ne doit pas attendre le serveur.
        guard model.phase == .ready || model.phase == .launching, let context = model.context else {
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
        // Au premier passage, rien à défaire : l'activité encore affichée (app relancée par un de ses boutons)
        // est celle de la séance gardée, elle doit être reprise et non effacée.
        if userID != nil { teardown() }
        userID = id

        let folder = URL.applicationSupportDirectory.appending(path: "Fadio", directoryHint: .isDirectory)
        let store = FileLiveWorkoutStore(url: folder.appending(path: "workout-live-\(id).json"))
        // La démo repart toujours de zéro : pas de séance laissée par une capture précédente.
        if model.isDemo { store.save(nil) }
        let engine = LiveWorkoutModel(context: context,
                                      store: store,
                                      resolver: resolver,
                                      deviceId: UIDevice.current.identifierForVendor?.uuidString)
        let savedRest = UserDefaults.standard.double(forKey: Self.defaultRestKey)
        if savedRest > 0 { engine.defaultRestSec = savedRest }
        engine.onChange = { [weak self] state in self?.stateChanged(state) }
        catalog = ExerciseCatalogModel(context: context,
                                       persistence: FileExerciseCatalogPersistence(url: folder.appending(path: "exercises-\(id).json")))
        catalog?.habitSort = ExerciseHabitSort(rawValue: UserDefaults.standard.string(forKey: Self.habitSortKey) ?? "") ?? .recent
        // Les muscles, les calories et le type d'exercice se lisent dans le catalogue de l'iPhone.
        engine.catalogLookup = { [weak self] id in self?.catalog?.exercise(id: id) }
        self.engine = engine
        WorkoutActivityBridge.handler = { [weak self] action in await self?.perform(action) }
        if engine.restore() {
            if model.router.liveWorkout == nil { pendingResume = engine.state }
        } else {
            // Aucune séance gardée : ni le widget ni l'écran verrouillé ne doivent en montrer une ancienne.
            updateWidget(card: nil, name: nil)
            activity.endOrphans()
        }
        Task { await loadCatalogIfNeeded() }
    }

    /// Sans le catalogue, ni animations ni muscles pendant la séance ; sans les types choisis, un échauffement demanderait des kilos.
    func loadCatalogIfNeeded() async {
        guard let catalog else { return }
        // Un catalogue gardé incomplet (ancienne limite) se complète aussi.
        if catalog.needsDownload, !catalog.isLoading { await catalog.refresh() }
        await catalog.loadUnitChoices()
        engine?.fillInfo()
        // « Mes exercices » est prêt quand on ouvre le choix d'un exercice.
        await catalog.loadUsage()
    }

    /// « Type d'exercice » : poids, durée ou cardio. S'applique à la séance en cours, puis suit l'exercice partout.
    func setKind(_ kind: LiveExerciseKind, exerciseId: String) {
        engine?.setKind(kind, exerciseId: exerciseId)
        Haptics.tap()
        Task { await catalog?.setUnitChoice(kind.unitChoice, exerciseId: exerciseId) }
    }

    /// L'exercice du catalogue (animation, consignes) ; à défaut, ce que la séance en sait.
    func exercise(for item: LiveExercise) -> Exercise? {
        catalog?.exercise(id: item.exerciseId) ?? Exercise(id: item.exerciseId, name: item.name)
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
        notifier.clear()
        WorkoutActivityBridge.handler = nil
        widgetReload?.cancel()
        widgetReload = nil
    }

    /// Les boutons de la Live Activity et des widgets.
    func perform(_ action: WorkoutActivityAction) async {
        guard let engine else { return }
        switch action {
        case .completeSet:
            // Un cardio se valide dans l'app, avec sa durée et sa distance.
            guard engine.current?.exercise.isCardio != true else { return }
            await engine.completeCurrentSet()
        case .addRest: engine.addRest(30)
        case .skipRest: engine.skipRest()
        case .togglePause:
            // Pendant un cardio, le bouton arrête son chrono ; la séance, elle, continue.
            if engine.state?.cardio != nil, engine.state?.isPaused != true {
                await engine.toggleCardioPause()
            } else {
                await engine.togglePause()
            }
        case .fewerReps: engine.adjustCurrentReps(by: -1)
        case .moreReps: engine.adjustCurrentReps(by: 1)
        }
        // Lancée en arrière-plan par un bouton, l'app peut être suspendue juste après : on redessine tout de suite.
        reloadWidgetNow()
        await activity.settle()
        await notifier.settle()
    }

    struct SpokenProgress {
        /// La série suivante ; nil si c'était la dernière.
        var next: String?
        var restSeconds: Int?
    }

    /// « Série faite », dit à Siri : valide la série en cours (et reprend la séance si elle était en pause).
    /// Nil sans séance en cours, ou sans série à faire.
    func completeSetAloud() async -> SpokenProgress? {
        guard let engine, let current = engine.current, !current.exercise.isCardio else { return nil }
        if engine.state?.isPaused == true { await perform(WorkoutActivityAction.togglePause) }
        await perform(WorkoutActivityAction.completeSet)
        let rest = engine.state?.rest.map { Int($0.endsAt.timeIntervalSinceNow.rounded()) }
        return SpokenProgress(next: engine.current.map { Self.nextLine($0.exercise, $0.set) },
                              restSeconds: rest.flatMap { $0 > 0 ? $0 : nil })
    }

    /// Un bouton de la notification de fin de repos. « Série faite » ne vaut que pour la série annoncée :
    /// si elle a été validée entre-temps (écran, îlot), on ne valide pas la suivante par erreur.
    func perform(_ action: RestNotifier.Action, forSet setID: String?) async {
        switch action {
        case .addRest:
            await perform(WorkoutActivityAction.addRest)
        case .completeSet:
            guard let current = engine?.current, setID == nil || current.set.id == setID else { return }
            await perform(WorkoutActivityAction.completeSet)
        }
    }

    private func stateChanged(_ state: LiveWorkoutState?) {
        guard let state else {
            if let engine, case .finished = engine.phase, let finished = engine.lastFinished {
                activity.finish(card: LiveSessionCard(finished: finished, now: .now, texts: Self.cardTexts))
            } else {
                activity.end()
            }
            notifier.clear()
            updateWidget(card: nil, name: nil)
            return
        }
        let name = state.name ?? String(localized: "workout.defaultName")
        let card = LiveSessionCard(state: state, now: .now, texts: Self.cardTexts)
        activity.update(sessionName: name, startedAt: state.startedAt, card: card)
        updateWidget(card: card, name: name)

        let set = state.position.map { state.exercises[$0.exerciseIndex].sets[$0.setIndex] }
        let exercise = state.position.map { state.exercises[$0.exerciseIndex] }
        var next: String?
        if let exercise, let set { next = Self.nextLine(exercise, set) }
        let hasReps = set?.reps != nil || set?.weightKg != nil || exercise?.target?.repMin != nil || exercise?.target?.repMax != nil
        notifier.sync(rest: state.rest, isPaused: state.isPaused,
                      announcement: .init(next: next,
                                          round: state.round.map { String(localized: "workout.round.position \($0.number) \($0.total)") },
                                          setID: set?.id, isTimed: !hasReps || exercise?.kind != .strength,
                                          activity: exercise?.name),
                      cardio: state.cardio,
                      preferences: alertPreferences)
    }

    /// Les alertes de séance choisies dans Réglages › Rappels.
    private var alertPreferences: WorkoutAlertPreferences {
        DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: AppModel.current?.userID)).workoutAlerts
    }

    /// L'app revient à l'écran : si iOS a arrêté l'activité en direct (au bout de 8 heures), on la relance ;
    /// les alertes suivent aussi un réglage qui vient de changer.
    func refreshActivity() {
        guard let state = engine?.state else { return }
        activity.allowRestart()
        stateChanged(state)
    }

    private static func nextLine(_ exercise: LiveExercise, _ set: LiveSet) -> String {
        "\(exercise.name) · \(WorkoutText.plan(exercise, set))"
    }

    private static var cardTexts: LiveSessionCard.Texts {
        LiveSessionCard.Texts(
            detail: { set, number, count in String(localized: "workout.activity.detail \(number) \(count) \(WorkoutText.setLine(set))") },
            next: { exercise, set in nextLine(exercise, set) },
            allDone: String(localized: "workout.activity.allDone"),
            defaultName: String(localized: "workout.defaultName"),
            cardio: { timer in
                timer.goalSec.map { String(localized: "workout.cardio.status.goal \(WorkoutText.clock($0))") } ?? String(localized: "workout.cardio.status.free")
            })
    }

    private func updateWidget(card: LiveSessionCard?, name: String?) {
        // Sans groupe d'apps (app non signée, CI), il n'y a pas de widget à nourrir.
        guard let directory = FadioShared.containerURL else { return }
        let changed = WorkoutWidgetStore(directory: directory).update { snapshot in
            snapshot.live = card
            snapshot.sessionName = name
        }
        guard changed else { return }
        widgetReload?.cancel()
        widgetReload = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.reloadWidgetNow()
        }
    }

    private func reloadWidgetNow() {
        guard widgetReload != nil else { return }
        widgetReload?.cancel()
        widgetReload = nil
        WidgetCenter.shared.reloadTimelines(ofKind: FadioShared.WidgetKind.workout)
    }
}

/// La Live Activity de la séance (îlot dynamique, écran verrouillé). Son affichage est dans l'extension.
@MainActor
final class WorkoutActivityController {
    private var activity: ActivityKit.Activity<WorkoutActivityAttributes>?
    private var last: LiveSessionCard?
    /// La dernière mise à jour envoyée à iOS.
    private var sending: Task<Void, Never>?

    /// Attend que la dernière mise à jour soit partie (avant de rendre la main à iOS).
    func settle() async { await sending?.value }

    /// L'utilisateur a balayé l'activité : on ne la lui remet pas sous les yeux à chaque série.
    private var isHidden = false

    private static let requestedAtKey = "workoutActivityRequestedAt"
    /// iOS arrête une activité au bout de 8 heures.
    private static let systemLimit: TimeInterval = 8 * 3600 - 60

    /// L'app est rouverte pendant la séance : l'activité peut revenir, même balayée.
    func allowRestart() {
        dropIfOver()
        isHidden = false
    }

    /// Une activité arrêtée par iOS garde son objet, mais plus rien de ce qu'on lui envoie ne s'affiche :
    /// on l'oublie pour en lancer une neuve.
    private func dropIfOver() {
        guard let current = activity else { return }
        let state = current.activityState
        guard state == .ended || state == .dismissed else { return }
        let age = Date.now.timeIntervalSince1970 - UserDefaults.standard.double(forKey: Self.requestedAtKey)
        isHidden = state == .dismissed && age < Self.systemLimit
        activity = nil
        last = nil
    }

    func update(sessionName: String, startedAt: Date, card content: LiveSessionCard) {
        dropIfOver()
        if activity == nil {
            // Reprise après un redémarrage : on retrouve l'activité de CETTE séance ; une autre (séance
            // précédente mal fermée) est terminée pour ne pas afficher deux séances.
            for running in ActivityKit.Activity<WorkoutActivityAttributes>.activities {
                // La date gardée sur disque peut être arrondie à la seconde ; « périmée » = repos fini, toujours affichée.
                let isSame = abs(running.attributes.startedAt.timeIntervalSince(startedAt)) < 1
                let isShown = running.activityState == .active || running.activityState == .stale
                if isSame, isShown, activity == nil {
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
            sending = Task { await activity.update(ActivityContent(state: content, staleDate: content.restEndsAt)) }
            return
        }
        guard !isHidden, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = WorkoutActivityAttributes(sessionName: sessionName, startedAt: startedAt)
        activity = try? ActivityKit.Activity<WorkoutActivityAttributes>.request(attributes: attributes, content: ActivityContent(state: content, staleDate: content.restEndsAt), pushType: nil)
        guard activity != nil else { return }
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.requestedAtKey)
        last = content
    }

    /// La séance est terminée : son petit bilan reste un quart d'heure sur l'écran verrouillé.
    func finish(card: LiveSessionCard) {
        guard let finished = activity else { return end() }
        activity = nil
        isHidden = false
        last = nil
        sending = Task { await finished.end(ActivityContent(state: card, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(15 * 60))) }
    }

    /// Ferme les activités d'une séance qui n'existe plus, sans toucher au bilan d'une séance terminée.
    func endOrphans() {
        for item in ActivityKit.Activity<WorkoutActivityAttributes>.activities where item.activityState == .active || item.activityState == .stale {
            Task { await item.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func end() {
        let running = ActivityKit.Activity<WorkoutActivityAttributes>.activities
        activity = nil
        isHidden = false
        last = nil
        for item in running {
            Task { await item.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
