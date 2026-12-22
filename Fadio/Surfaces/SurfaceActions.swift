import Foundation
import UIKit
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
    /// `accountOnly` : le compte suffit, sans attendre le profil et les réponses du serveur (bouton d'un widget).
    static func readyContext(accountOnly: Bool = false) async throws -> (AppModel, FadioContext) {
        guard let model = AppModel.current else { throw SurfaceIntentError.unavailable }
        if model.context == nil {
            let start = Task { await model.start() }
            if !accountOnly { await start.value }
            var waited = 0
            while model.phase == .launching && !(accountOnly && model.context != nil) && waited < 100 {
                try? await Task.sleep(for: .milliseconds(50))
                waited += 1
            }
        }
        if accountOnly, model.phase == .launching, let context = model.context { return (model, context) }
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
        guard WorkoutActivityBridge.handler == nil, let ready = try? await readyContext(accountOnly: true) else { return }
        await WorkoutCenter.shared.configure(model: ready.0)
    }

    /// D'abord ce qui se voit : l'ajout est noté sur disque et le widget redessiné. L'envoi suit, sans faire attendre.
    static func logWater(milliliters: Int) async throws {
        if let directory = FadioShared.containerURL,
           let snapshot = WidgetSnapshotStore(directory: directory).load(), snapshot.isCurrent(at: .now) {
            try WaterInbox(directory: directory).add(.init(milliliters: milliliters, day: snapshot.day))
            bumpSnapshotWater(liters: Double(milliliters) / 1000, now: .now)
            sendPendingWater()
            return
        }
        // Rien d'affiché pour aujourd'hui (nouvelle journée, app jamais ouverte) : le chemin complet.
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

    private static var isSendingWater = false

    /// Remet à la file d'envoi l'eau notée par les widgets, puis relit la journée. iOS laisse à l'app
    /// quelques secondes en arrière-plan ; sinon, ce sera à la prochaine ouverture.
    static func sendPendingWater() {
        guard !isSendingWater, let directory = FadioShared.containerURL else { return }
        let inbox = WaterInbox(directory: directory)
        guard !inbox.entries().isEmpty else { return }
        isSendingWater = true
        let time = BackgroundTime(name: "water")
        Task {
            await sendWater(from: inbox)
            isSendingWater = false
            time.end()
        }
    }

    private static func sendWater(from inbox: WaterInbox) async {
        // D'autres taps peuvent arriver pendant l'envoi : on recommence tant qu'il en reste.
        while !inbox.entries().isEmpty {
            guard let (model, context) = try? await readyContext(accountOnly: true) else { return }
            for entry in inbox.entries() {
                do {
                    let request = try Endpoints.logWater(liters: Double(entry.milliliters) / 1000, on: entry.day)
                    try await context.writer.enqueue(request, label: String(localized: "surfaces.queue.water \(entry.milliliters)"))
                    try inbox.remove(entry.id)
                } catch {
                    return
                }
            }
            await model.flush()
            // Hors ligne, le widget garde l'ajout déjà montré.
            if model.pendingCount == 0 { await refreshSnapshot(model: model, afterWater: true) }
        }
    }

    private static func bumpSnapshotWater(liters: Double, now: Date) {
        guard let directory = FadioShared.containerURL else { return }
        let store = WidgetSnapshotStore(directory: directory)
        guard let snapshot = store.load() else { return }
        let bumped = snapshot.addingPendingWater(liters: liters, at: now)
        guard bumped != snapshot else { return }
        try? store.save(bumped)
        for kind in [FadioShared.WidgetKind.water, FadioShared.WidgetKind.today, FadioShared.WidgetKind.lockScreen] {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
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
    static func refreshSnapshot(model: AppModel, afterWater: Bool = false) async {
        // De l'eau part vers le serveur : une lecture faite maintenant pourrait l'ignorer et faire reculer le widget.
        // L'envoi relit la journée lui-même quand il a fini.
        guard afterWater || !isSendingWater else { return }
        guard let directory = FadioShared.containerURL, let context = model.context else { return }
        let store = WidgetSnapshotStore(directory: directory)
        guard let summary: Fresh<DaySummary> = try? await context.reader.fetch(Endpoints.day(context.today)) else { return }
        guard WidgetSnapshot.shouldReplace(store.load(), withStaleRead: summary.isStale, day: summary.value.day ?? context.today)
        else { return }
        guard afterWater || !isSendingWater else { return }
        let snapshot = WidgetSnapshot(summary: summary.value, fallbackDay: context.today, timeZone: context.timeZone(),
                                      now: context.now(), hour: context.hour,
                                      liveWorkoutName: liveWorkoutName(model.router.liveWorkout))
            // Un tap arrivé pendant la lecture compte déjà.
            .addingPendingWater(liters: WaterInbox(directory: directory).liters(on: summary.value.day ?? context.today), at: context.now())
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
        WaterInbox(directory: directory).clear()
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

/// Un peu de temps en arrière-plan pour finir un envoi. À terminer une fois, par l'app ou par iOS.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
