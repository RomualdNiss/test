import Foundation

// Ce qui n'a pas de backend et reste sur l'iPhone (refonte, lot 3) : la séance à deux
// (partenaire et ses charges notées à la main) et les disques disponibles.

/// Un petit stockage de données (UserDefaults dans l'app, mémoire dans les tests).
public protocol WorkoutLocalStoring: AnyObject, Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

public final class InMemoryWorkoutStore: WorkoutLocalStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(for key: String) -> Data? { lock.withLock { values[key] } }
    public func set(_ data: Data?, for key: String) { lock.withLock { values[key] = data } }
}

/// La séance à deux, sur cet iPhone : chacun fait les mêmes exercices avec ses propres charges.
/// FitTrack n'a pas de route pour la partager : le partenaire et ses charges sont notés ici.
public struct DuoWorkout: Codable, Equatable, Sendable {
    public var partnerName: String
    public var routineId: String?
    public var dayId: String?
    /// Les charges du partenaire, par exercice du catalogue (texte libre : « 62,5 × 6 »).
    public var partnerLoads: [String: String]

    public init(partnerName: String = "", routineId: String? = nil, dayId: String? = nil, partnerLoads: [String: String] = [:]) {
        self.partnerName = partnerName
        self.routineId = routineId
        self.dayId = dayId
        self.partnerLoads = partnerLoads
    }

    public var hasPartner: Bool { !partnerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Lecture et écriture des réglages locaux du domaine Séance.
@MainActor
public final class WorkoutLocalMemory {
    private let store: WorkoutLocalStoring
    static let duoKey = "workout.duo"

    public init(store: WorkoutLocalStoring) {
        self.store = store
    }

    public var duo: DuoWorkout {
        get {
            guard let data = store.data(for: Self.duoKey),
                  let value = try? JSONDecoder().decode(DuoWorkout.self, from: data) else { return DuoWorkout() }
            return value
        }
        set {
            var cleaned = newValue
            cleaned.partnerName = String(newValue.partnerName.prefix(40))
            cleaned.partnerLoads = newValue.partnerLoads.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            store.set(try? JSONEncoder().encode(cleaned), for: Self.duoKey)
        }
    }

    public func setPartnerLoad(_ text: String, for exerciseId: String) {
        var current = duo
        current.partnerLoads[exerciseId] = text
        duo = current
    }

    public func resetDuo() {
        store.set(nil, for: Self.duoKey)
    }
}
