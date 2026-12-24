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
        SurfaceIntentBridge.addFood = { id in
            try await SurfaceActions.addFood(id: id)
        }
        SurfaceIntentBridge.startFast = { try await FastingCenter.shared.start() }
        SurfaceIntentBridge.endFast = { try await FastingCenter.shared.end() }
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
           let stored = WidgetSnapshotStore(directory: directory).load() {
            // Premier verre d'une nouvelle journée, app pas encore ouverte : la journée commence ici.
            let snapshot = stored.displayed(at: .now)
            if snapshot != stored { try WidgetSnapshotStore(directory: directory).save(snapshot) }
            try WaterInbox(directory: directory).add(.init(milliliters: milliliters, day: snapshot.day))
            bumpSnapshotWater(liters: Double(milliliters) / 1000, now: .now)
            sendPendingWater()
            return
        }
        // Rien d'affiché (app jamais ouverte) : le chemin complet.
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

    /// L'eau du jour telle que le widget la montre (ajouts pas encore envoyés compris), et l'objectif.
    static func waterToday() -> (drunk: Double, goal: Double)? {
        guard let snapshot = FadioShared.containerURL.flatMap({ WidgetSnapshotStore(directory: $0).load() }),
              snapshot.isCurrent(at: .now), let drunk = snapshot.waterLiters, let goal = snapshot.waterGoalLiters, goal > 0 else { return nil }
        return (drunk, goal)
    }

    // MARK: Repas

    private static let mealWriter = QuickMealWriter()
    private static var isSendingFoods = false

    /// Un aliment du widget Repas rapide : noté sur disque, confirmé sur le widget, puis envoyé.
    static func addFood(id: String) async throws {
        guard let directory = FadioShared.containerURL else { throw SurfaceIntentError.unavailable }
        let file = QuickFoodsSnapshot.file(in: directory)
        guard var snapshot = file.load(), let food = snapshot.foods.first(where: { $0.id == id }) else { throw SurfaceIntentError.unavailable }
        let now = Date.now
        try FoodInbox(directory: directory).add(.init(food: food, at: now))
        snapshot.lastAdded = .init(name: food.name, at: now)
        _ = try? file.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: FadioShared.WidgetKind.meals)
        sendPendingFoods()
    }

    /// Remet à la file les aliments notés par le widget (comme `sendPendingWater`).
    static func sendPendingFoods() {
        guard !isSendingFoods, let directory = FadioShared.containerURL else { return }
        let inbox = FoodInbox(directory: directory)
        guard !inbox.entries().isEmpty else { return }
        isSendingFoods = true
        let time = BackgroundTime(name: "meal")
        Task {
            await sendFoods(from: inbox)
            isSendingFoods = false
            time.end()
        }
    }

    private static func sendFoods(from inbox: FoodInbox) async {
        while !inbox.entries().isEmpty {
            guard let (model, context) = try? await readyContext(accountOnly: true) else { return }
            for entry in inbox.entries() {
                do {
                    try await mealWriter.add([entry.food.source], at: entry.at, context: context, labels: NutritionText.writeLabels)
                    try inbox.remove(entry.id)
                } catch {
                    return
                }
            }
            await finishMeals(model: model)
        }
    }

    /// Ce que Siri a compris d'un repas dicté, pas encore ajouté.
    static func readMeal(_ text: String) async throws -> SpokenMeal {
        let (_, context) = try await readyContext()
        do {
            return try await SpokenMealReader.read(text, context: context)
        } catch SpokenMealError.notUnderstood(let names) {
            throw SurfaceIntentError.unknownFood(names)
        }
    }

    /// Ajoute le repas confirmé ; rend le moment de la journée choisi.
    static func addMeal(_ meal: SpokenMeal) async throws -> String {
        let (model, context) = try await readyContext()
        let slot = try await mealWriter.add(meal.sources, at: context.now(), context: context, labels: NutritionText.writeLabels)
        await finishMeals(model: model)
        return slot
    }

    private static func finishMeals(model: AppModel) async {
        await model.flush()
        // Hors ligne, le prochain ajout doit retrouver le repas créé ici ; une fois tout envoyé, le serveur le donne.
        guard model.pendingCount == 0 else { return }
        mealWriter.forgetCreatedMeals()
        await refreshSnapshot(model: model)
    }

    private static func bumpSnapshotWater(liters: Double, now: Date) {
        guard let directory = FadioShared.containerURL else { return }
        let store = WidgetSnapshotStore(directory: directory)
        guard let snapshot = store.load() else { return }
        let bumped = snapshot.addingPendingWater(liters: liters, at: now)
        guard bumped != snapshot else { return }
        try? store.save(bumped)
        ReminderCenter.shared.waterChanged(liters: bumped.waterLiters, goal: bumped.waterGoalLiters, day: bumped.day)
        for kind in [FadioShared.WidgetKind.water, FadioShared.WidgetKind.today, FadioShared.WidgetKind.lockScreen] {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    static func logWeight(kilograms: Double) async throws {
        let (model, context) = try await readyContext()
        let request = try Endpoints.quickLog(.weight(kilograms, on: context.today))
        try await context.writer.enqueue(request, label: String(localized: "surfaces.queue.weight"))
        setWidgetWeight(kilograms, on: context.today)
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
        if !summary.isStale, let kg = summary.value.entry?.weight { setWidgetWeight(kg, on: summary.value.day ?? context.today) }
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

    private static var trendsReadAt: Date?

    /// Repas rapide, Poids et Semaine sport. Ils changent lentement : relus au plus toutes les dix minutes,
    /// sauf `force` (une séance vient de commencer ou de finir).
    static func refreshTrends(model: AppModel, force: Bool = false) async {
        guard !model.isDemo, let directory = FadioShared.containerURL, let context = model.context else { return }
        if !force, let last = trendsReadAt, Date.now.timeIntervalSince(last) < 10 * 60 { return }
        trendsReadAt = .now
        let account = model.userID
        let target = model.profile?.targetWeightKg
        async let foods = TrendWidgetLoader.quickFoods(context: context)
        async let weight = TrendWidgetLoader.weight(context: context, targetKg: target)
        async let week = TrendWidgetLoader.sportWeek(context: context)
        let (newFoods, newWeight, newWeek) = await (foods, weight, week)
        // Déconnexion (ou autre compte) pendant la lecture : ne rien remettre sur l'écran d'accueil.
        guard model.context != nil, model.userID == account else { return }
        if let newFoods {
            let file = QuickFoodsSnapshot.file(in: directory)
            save(QuickFoodsSnapshot(foods: newFoods, lastAdded: file.load()?.lastAdded), to: file, kind: FadioShared.WidgetKind.meals)
        }
        if let newWeight { save(newWeight, to: WeightWidgetSnapshot.file(in: directory), kind: FadioShared.WidgetKind.weight) }
        if let newWeek { save(newWeek, to: SportWeekSnapshot.file(in: directory), kind: FadioShared.WidgetKind.week) }
        if newFoods == nil || newWeight == nil || newWeek == nil { trendsReadAt = nil }
    }

    /// La pesée du jour, montrée sans attendre la prochaine lecture du mois.
    private static func setWidgetWeight(_ kilograms: Double, on day: DayKey) {
        guard let directory = FadioShared.containerURL else { return }
        let file = WeightWidgetSnapshot.file(in: directory)
        guard let snapshot = file.load() else { return }
        save(snapshot.setting(kilograms, on: day), to: file, kind: FadioShared.WidgetKind.weight)
    }

    private static func save<Value>(_ value: Value, to file: SurfaceFile<Value>, kind: String) {
        if (try? file.save(value)) == true { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    /// Déconnexion : les widgets ne montrent plus rien du compte.
    static func clearSnapshot() {
        nextWorkoutReadAt = nil
        trendsReadAt = nil
        mealWriter.forgetCreatedMeals()
        FastingCenter.shared.detach()
        guard let directory = FadioShared.containerURL else { return }
        WorkoutWidgetStore(directory: directory).clear()
        WidgetSnapshotStore(directory: directory).clear()
        WaterInbox(directory: directory).clear()
        FoodInbox(directory: directory).clear()
        QuickFoodsSnapshot.file(in: directory).clear()
        WeightWidgetSnapshot.file(in: directory).clear()
        SportWeekSnapshot.file(in: directory).clear()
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
