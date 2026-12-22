import Foundation
import WidgetKit
import FadioFeatures

/// Branche les intents partagés (`FadioShared/SurfaceIntents.swift`) sur l'app.
@MainActor
enum SurfaceIntentHandlers {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        SurfaceIntentBridge.logWater = { milliliters in
            try await SurfaceActions.logWater(milliliters: milliliters)
        }
        SurfaceIntentBridge.openHandler = { link in
            SurfaceInbox.shared.receive(link)
        }
        SurfaceIntentBridge.prepareWorkout = {
            await SurfaceActions.prepareWorkout()
        }
    }
}

/// Ce que les intents font dans l'app : écrire via la file (marche hors ligne), lire la journée,
/// et rafraîchir l'instantané des widgets.
@MainActor
enum SurfaceActions {
    /// L'app prête à écrire pour le compte connecté. Lancée en arrière-plan par un intent, elle n'a pas
    /// encore d'écran : on démarre la session nous-mêmes et on attend la fin du lancement (5 s au plus).
    static func readyContext() async throws -> (AppModel, FadioContext) {
        guard let model = AppModel.current else { throw SurfaceIntentError.unavailable }
        if model.context == nil {
            await model.start()
            var waited = 0
            while model.phase == .launching && waited < 50 {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
        }
        switch model.phase {
        case .signedOut: throw SurfaceIntentError.signedOut
        case .launching: throw SurfaceIntentError.unavailable
        case .onboarding, .ready, .blocked: break
        }
        guard let context = model.context else { throw SurfaceIntentError.signedOut }
        return (model, context)
    }

    /// Les boutons de la Live Activity peuvent réveiller l'app sans écran : on crée le moteur de séance
    /// (il relit la séance gardée sur disque) avant d'exécuter l'action.
    static func prepareWorkout() async {
        guard WorkoutActivityBridge.handler == nil, let ready = try? await readyContext() else { return }
        await WorkoutCenter.shared.configure(model: ready.0)
    }

    static func logWater(milliliters: Int) async throws {
        let (model, context) = try await readyContext()
        let request = try Endpoints.logWater(liters: Double(milliliters) / 1000, on: context.today)
        try await context.writer.enqueue(request, label: String(localized: "surfaces.queue.water \(milliliters)"))
        // Lancée par un widget, l'app peut être suspendue juste après : on tente l'envoi tout de suite.
        await model.flush()
        if model.pendingCount > 0 {
            // Pas encore envoyé (hors ligne) : le widget montre quand même le verre ajouté.
            bumpSnapshotWater(liters: Double(milliliters) / 1000, now: context.now())
        } else {
            await refreshSnapshot(model: model)
        }
    }

    private static func bumpSnapshotWater(liters: Double, now: Date) {
        guard let directory = FadioShared.containerURL else { return }
        let store = WidgetSnapshotStore(directory: directory)
        guard let snapshot = store.load() else { return }
        let bumped = snapshot.addingPendingWater(liters: liters, at: now)
        guard bumped != snapshot else { return }
        try? store.save(bumped)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func logWeight(kilograms: Double) async throws {
        let (model, context) = try await readyContext()
        let request = try Endpoints.quickLog(.weight(kilograms, on: context.today))
        try await context.writer.enqueue(request, label: String(localized: "surfaces.queue.weight"))
        await model.flush()
        await refreshSnapshot(model: model)
    }

    /// Les restes du jour selon l'API (cache si hors ligne).
    static func remainingToday() async throws -> (RemainingToday, isStale: Bool) {
        let (_, context) = try await readyContext()
        let summary: Fresh<DaySummary> = try await context.reader.fetch(Endpoints.day(context.today))
        return (RemainingToday(summary: summary.value), summary.isStale)
    }

    // MARK: Instantané des widgets

    /// Relit la journée et réécrit l'instantané lu par les widgets. Sans groupe d'apps (app non signée), ne fait rien.
    static func refreshSnapshot(model: AppModel) async {
        guard let directory = FadioShared.containerURL, let context = model.context else { return }
        let store = WidgetSnapshotStore(directory: directory)
        guard let summary: Fresh<DaySummary> = try? await context.reader.fetch(Endpoints.day(context.today)) else { return }
        guard WidgetSnapshot.shouldReplace(store.load(), withStaleRead: summary.isStale, day: summary.value.day ?? context.today)
        else { return }
        let snapshot = WidgetSnapshot(summary: summary.value, fallbackDay: context.today, timeZone: context.timeZone(),
                                      now: context.now(), hour: context.hour,
                                      liveWorkoutName: liveWorkoutName(model.router.liveWorkout))
        // Même contenu qu'avant (à l'heure près) : on n'use pas le budget de rechargement des widgets.
        if var previous = store.load() {
            previous.generatedAt = snapshot.generatedAt
            if previous == snapshot { return }
        }
        try? store.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static var nextWorkoutReadAt: Date?

    /// La prochaine séance, pour le widget Séance. Relue au plus toutes les cinq minutes, sauf `force`
    /// (une séance vient de commencer ou de finir) : elle change rarement.
    static func refreshNextWorkout(model: AppModel, force: Bool = false) async {
        guard let directory = FadioShared.containerURL, let context = model.context else { return }
        if !force, let last = nextWorkoutReadAt, Date.now.timeIntervalSince(last) < 5 * 60 { return }
        nextWorkoutReadAt = .now
        guard let loaded = await NextWorkoutLoader.load(context: context), model.context != nil else { return }
        let changed = WorkoutWidgetStore(directory: directory).update { snapshot in
            snapshot.next = loaded.next
            snapshot.nextDay = context.today
            snapshot.timeZoneID = context.timeZone().identifier
        }
        if changed { WidgetCenter.shared.reloadTimelines(ofKind: FadioShared.WidgetKind.workout) }
    }

    /// Déconnexion : les widgets ne montrent plus rien du compte.
    static func clearSnapshot() {
        nextWorkoutReadAt = nil
        guard let directory = FadioShared.containerURL else { return }
        WorkoutWidgetStore(directory: directory).clear()
        WidgetSnapshotStore(directory: directory).clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func liveWorkoutName(_ start: WorkoutStart?) -> String? {
        switch start {
        case nil: return nil
        case .routineDay(_, _, let name): return name
        case .empty(let name): return name ?? String(localized: "surfaces.workout.defaultName")
        case .planned, .resume: return String(localized: "surfaces.workout.defaultName")
        }
    }
}
