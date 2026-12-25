import Foundation
import HealthKit
import FadioFeatures

/// Santé, côté iPhone : pas (cumul par jour) et poids. Lecture seule ; l'écriture des séances est dans `HealthKitWorkouts`.
final class HealthKitSource: HealthDataSource, @unchecked Sendable {
    private let store = HKHealthStore()
    private let lock = NSLock()
    private var observers: [HKObserverQuery] = []

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.bodyMass)]
    }

    /// Observe les pas et les pesées. Santé appelle `onChange` à chaque ajout ou suppression, y compris
    /// app fermée (livraison en arrière-plan : au plus une fois par heure pour les pas, tout de suite pour
    /// une pesée). `onChange` reçoit la fonction à appeler une fois la synchro faite : Santé attend ce signal
    /// avant de laisser l'app se rendormir, et espace ses réveils si on l'oublie.
    func startObserving(onChange: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void) {
        let types: [(HKQuantityType, HKUpdateFrequency)] = [
            (HKQuantityType(.stepCount), .hourly),
            (HKQuantityType(.bodyMass), .immediate),
        ]
        let started: Bool = lock.withLock {
            guard observers.isEmpty else { return false }
            observers = types.map { type, _ in
                HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                    guard error == nil else { completion(); return }
                    onChange(completion)
                }
            }
            return true
        }
        guard started else { return }
        for query in lock.withLock({ observers }) { store.execute(query) }
        for (type, frequency) in types {
            store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
        }
    }

    /// Plus d'observation ni de réveil en arrière-plan (synchro coupée, compte déconnecté).
    func stopObserving() {
        let running = lock.withLock { () -> [HKObserverQuery] in
            defer { observers = [] }
            return observers
        }
        for query in running { store.stop(query) }
        store.disableAllBackgroundDelivery { _, _ in }
    }

    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    func dailySteps(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [DayKey: Double] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let anchor = calendar.startOfDay(for: start)
        let predicate = HKQuery.predicateForSamples(withStart: anchor, end: end, options: .strictStartDate)
        let store = self.store
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(.stepCount),
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: anchor,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var steps: [DayKey: Double] = [:]
                collection?.enumerateStatistics(from: anchor, to: end) { statistics, _ in
                    guard let sum = statistics.sumQuantity() else { return }
                    steps[DayKey(date: statistics.startDate, timeZone: timeZone)] = sum.doubleValue(for: .count())
                }
                continuation.resume(returning: steps)
            }
            store.execute(query)
        }
    }

    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let store = self.store
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKQuantityType(.bodyMass), predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let kilograms = HKUnit.gramUnit(with: .kilo)
                let weights = (samples as? [HKQuantitySample] ?? []).map {
                    HealthWeightSample(date: $0.startDate, kilograms: $0.quantity.doubleValue(for: kilograms))
                }
                continuation.resume(returning: weights)
            }
            store.execute(query)
        }
    }
}

/// La synchro Apple Santé de l'app (une seule, partagée par la racine et l'écran Intégrations).
@MainActor
enum HealthSyncHub {
    private static let source = HealthKitSource()
    static let controller = HealthSyncController(source: source, store: UserDefaultsHealthMemoryStore())
    /// Le modèle de l'app qui synchronise quand Santé signale une donnée nouvelle.
    private static weak var app: AppModel?
    /// Gardé d'un lancement à l'autre : au lancement en arrière-plan par Santé, l'observation repart
    /// avant tout écran (c'est ce qu'exige la livraison en arrière-plan).
    private static let observeKey = "healthSyncObserving"

    /// Synchro automatique pour le compte connecté (lancement, retour dans l'app, réseau revenu,
    /// signal de Santé). Démarre l'observation de Santé si la synchro est activée.
    static func syncIfNeeded(app: AppModel) async {
        controller.configure(userID: app.profile?.id)
        if controller.isEnabled { startObserving(app: app) }
        guard app.isOnline, let context = app.context, let profile = app.profile else { return }
        await controller.syncIfNeeded(timeZone: profile.timeZone, using: context.reader)
    }

    /// Observe Santé : chaque ajout ou suppression de pas ou de pesée déclenche une synchro.
    static func startObserving(app: AppModel?) {
        if let app { self.app = app }
        guard controller.isAvailable else { return }
        UserDefaults.standard.set(true, forKey: observeKey)
        source.startObserving { completion in
            Task { @MainActor in
                controller.healthDataChanged()
                if let app = HealthSyncHub.app { await syncIfNeeded(app: app) }
                completion()
            }
        }
    }

    /// Au lancement (même en arrière-plan) : reprend l'observation si la synchro était active.
    static func resumeObservingIfNeeded() {
        guard UserDefaults.standard.bool(forKey: observeKey) else { return }
        startObserving(app: AppModel.current)
    }

    /// Synchro coupée : plus d'observation ni de réveil.
    static func stopObserving() {
        UserDefaults.standard.set(false, forKey: observeKey)
        source.stopObserving()
    }
}
