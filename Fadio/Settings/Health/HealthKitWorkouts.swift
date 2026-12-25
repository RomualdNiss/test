import Foundation
import HealthKit
import FadioFeatures

/// Écrit les séances de Fadio dans Santé. Santé ne laisse une app modifier ou effacer que ce qu'elle a elle-même
/// écrit : les entraînements de la montre ou d'autres apps ne sont jamais touchés.
final class HealthKitWorkoutWriter: HealthWorkoutWriting, @unchecked Sendable {
    private let store = HKHealthStore()
    private let energyType = HKQuantityType(.activeEnergyBurned)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var canWrite: Bool { store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized }

    func requestAuthorization() async throws {
        let types: Set<HKSampleType> = [HKObjectType.workoutType(), energyType]
        try await store.requestAuthorization(toShare: types, read: [])
    }

    func save(_ record: HealthWorkoutRecord) async throws {
        try await remove(sessionId: record.sessionId)

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activityType(record.kind)
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
        // L'identifiant de la séance suit l'entraînement et ses calories : c'est par lui qu'on les retrouve.
        var metadata: [String: Any] = [HKMetadataKeyExternalUUID: record.sessionId]
        do {
            try await builder.beginCollection(at: record.start)
            if let calories = record.activeCalories, calories > 0, store.authorizationStatus(for: energyType) == .sharingAuthorized {
                let sample = HKQuantitySample(type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: calories),
                                              start: record.start, end: record.end, metadata: metadata)
                try await builder.addSamples([sample])
            }
            if let name = record.name { metadata[HKMetadataKeyWorkoutBrandName] = name }
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: record.end)
            _ = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    func remove(sessionId: String) async throws {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [sessionId])
        try await delete(HKObjectType.workoutType(), matching: predicate)
        if store.authorizationStatus(for: energyType) == .sharingAuthorized {
            try await delete(energyType, matching: predicate)
        }
    }

    private func delete(_ type: HKSampleType, matching predicate: NSPredicate) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            store.deleteObjects(of: type, predicate: predicate) { _, _, error in
                // Rien à effacer (première écriture) n'est pas un échec.
                if let error, (error as? HKError)?.code != .errorNoData {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private static func activityType(_ kind: HealthWorkoutRecord.Kind) -> HKWorkoutActivityType {
        switch kind {
        case .strength: return .traditionalStrengthTraining
        case .running: return .running
        case .walking: return .walking
        case .cycling: return .cycling
        case .rowing: return .rowing
        case .elliptical: return .elliptical
        case .swimming: return .swimming
        case .mobility: return .flexibility
        case .mixedCardio: return .mixedCardio
        case .other: return .other
        }
    }
}

/// La demande d'accès groupée du premier lancement : iOS n'ouvre qu'une fenêtre pour tout.
enum HealthAccess {
    static func request(measures: Bool, workouts: Bool) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = workouts ? [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)] : []
        let read: Set<HKObjectType> = measures ? [HKQuantityType(.stepCount), HKQuantityType(.bodyMass)] : []
        try? await HKHealthStore().requestAuthorization(toShare: share, read: read)
    }
}

/// L'envoi des séances vers Santé (un seul, partagé par la racine et l'écran Intégrations).
@MainActor
enum HealthWorkoutsHub {
    static let controller = HealthWorkoutsController(writer: HealthKitWorkoutWriter(), store: UserDefaultsHealthWorkoutsStore())

    static func syncIfNeeded(app: AppModel) async {
        // La démo ne laisse jamais de fausses séances dans Santé.
        controller.configure(userID: app.isDemo ? nil : app.userID)
        guard controller.isEnabled, app.isOnline, let context = app.context else { return }
        await controller.sync(today: context.today, using: context.reader)
    }
}
