import Foundation
import HealthKit
import FadioFeatures

/// Santé, côté iPhone : pas (cumul par jour) et poids. Lecture seule : Fadio n'écrit rien dans Santé.
final class HealthKitSource: HealthDataSource, @unchecked Sendable {
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.bodyMass)]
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
    static let controller = HealthSyncController(source: HealthKitSource(), store: UserDefaultsHealthMemoryStore())

    /// Après un envoi, les écrans se rechargent (un vidage de file, même vide, relance `syncGeneration`).
    static func afterSync(_ controller: HealthSyncController, app: AppModel) async {
        if case .done(let sentDays) = controller.state, sentDays > 0 {
            await app.flush()
        }
    }
}
