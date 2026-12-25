import Foundation
import Observation

// Apple Santé → Fadio. L'iPhone lit les pas (cumul par jour) et le poids (dernière pesée du jour), puis les envoie
// à `POST /integrations/apple-health/ingest` avec le jeton de l'utilisateur. L'écriture des séances est à part (`HealthWorkouts.swift`).
// HealthKit lui-même vit dans l'app (`Fadio/Settings/Health`) ; ici, la logique testable.

/// Une pesée lue dans Santé.
public struct HealthWeightSample: Equatable, Sendable {
    public var date: Date
    public var kilograms: Double

    public init(date: Date, kilograms: Double) {
        self.date = date
        self.kilograms = kilograms
    }
}

/// Ce que Santé sait faire pour Fadio (HealthKit dans l'app, un faux dans les tests).
public protocol HealthDataSource: Sendable {
    /// Santé existe sur cet appareil (pas sur iPad sans Santé, ni dans certains environnements).
    var isAvailable: Bool { get }
    /// Demande la lecture des pas et du poids (iOS ne dit jamais si la lecture a été refusée).
    func requestAuthorization() async throws
    /// Le cumul de pas par jour, les jours étant coupés dans `timeZone`.
    func dailySteps(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [DayKey: Double]
    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample]
}

/// Les règles de la synchro : quelle période relire, quelles journées envoyer.
public enum HealthSyncPlanner {
    /// Première synchro : un mois en arrière.
    public static let firstSyncDays = 30
    /// Ensuite : depuis la dernière synchro, moins deux jours (Santé reçoit parfois des données en retard).
    public static let overlapDays = 2
    /// Jamais plus d'un mois d'un coup.
    public static let maxDays = 30
    /// Un lot couvre au plus un mois : une synchro normale tient en un appel (limite : 20 par minute).
    public static let batchSize = 31

    /// La période à relire, bornes comprises.
    public static func window(lastSync: Date?, now: Date, timeZone: TimeZone) -> ClosedRange<DayKey> {
        let today = DayKey(date: now, timeZone: timeZone)
        let earliest = today.adding(days: -(maxDays - 1))
        guard let lastSync else { return today.adding(days: -(firstSyncDays - 1))...today }
        let start = DayKey(date: lastSync, timeZone: timeZone).adding(days: -overlapDays)
        return max(start, earliest)...today
    }

    /// Minuit (début) d'un jour dans un fuseau.
    public static func startOfDay(_ day: DayKey, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) ?? Date()
    }

    /// Une entrée par jour de la période : pas du jour (s'il y en a) et dernière pesée du jour.
    /// Une mesure absente reste absente : jamais zéro à la place d'une donnée inconnue.
    public static func entries(steps: [DayKey: Double], weights: [HealthWeightSample],
                               window: ClosedRange<DayKey>, timeZone: TimeZone) -> [HealthIngestEntry] {
        var latestWeight: [DayKey: HealthWeightSample] = [:]
        for sample in weights where sample.kilograms.isFinite && (20...400).contains(sample.kilograms) {
            let day = DayKey(date: sample.date, timeZone: timeZone)
            guard window.contains(day) else { continue }
            if let current = latestWeight[day], current.date >= sample.date { continue }
            latestWeight[day] = sample
        }
        var days = Set(latestWeight.keys)
        for (day, count) in steps where window.contains(day) && count.isFinite && count >= 1 {
            days.insert(day)
        }
        return days.sorted().map { day in
            let stepCount = steps[day].flatMap { $0.isFinite && $0 >= 1 ? Int($0.rounded()) : nil }
            let weight = latestWeight[day].map { ($0.kilograms * 100).rounded() / 100 }
            return HealthIngestEntry(date: day, steps: stepCount, weight: weight)
        }
    }

    /// Ajoute aux entrées les pesées effacées de Santé : un jour de la période pour lequel une pesée a été
    /// envoyée et que Santé n'a plus. L'entrée porte `weightRemoved` (la valeur envoyée alors).
    public static func withRemovals(_ entries: [HealthIngestEntry], window: ClosedRange<DayKey>,
                                    memory: HealthSyncMemory) -> [HealthIngestEntry] {
        var byDay = Dictionary(uniqueKeysWithValues: entries.map { ($0.date, $0) })
        for (key, digest) in memory.sent {
            guard let day = DayKey(key), window.contains(day), let sentWeight = weight(inDigest: digest) else { continue }
            if byDay[day]?.weight != nil { continue }
            var entry = byDay[day] ?? HealthIngestEntry(date: day)
            entry.weightRemoved = sentWeight
            byDay[day] = entry
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    /// Le poids d'une empreinte (`"pas|poids"`), nil si aucun poids n'avait été envoyé.
    static func weight(inDigest digest: String) -> Double? {
        let parts = digest.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return Double(parts[1])
    }

    /// L'empreinte de ce qu'on a envoyé pour un jour, pour ne pas renvoyer une journée inchangée.
    /// Une pesée effacée laisse « - » : la suppression part une fois, puis le jour est à jour.
    public static func digest(_ entry: HealthIngestEntry) -> String {
        let steps = entry.steps.map(String.init) ?? "-"
        let weight = entry.weight.map { String(format: "%.2f", $0) } ?? "-"
        return "\(steps)|\(weight)"
    }

    /// Les journées nouvelles ou changées depuis le dernier envoi.
    public static func unsent(_ entries: [HealthIngestEntry], memory: HealthSyncMemory) -> [HealthIngestEntry] {
        entries.filter { memory.sent[$0.date.rawValue] != digest($0) }
    }
}

/// Ce dont la synchro se souvient, par compte.
public struct HealthSyncMemory: Codable, Equatable, Sendable {
    public var enabled = false
    public var lastSyncAt: Date?
    /// Jour → empreinte de ce qui a été envoyé.
    public var sent: [String: String] = [:]

    public init(enabled: Bool = false, lastSyncAt: Date? = nil, sent: [String: String] = [:]) {
        self.enabled = enabled
        self.lastSyncAt = lastSyncAt
        self.sent = sent
    }

    /// Oublie les jours trop anciens pour être relus.
    public mutating func prune(before day: DayKey) {
        sent = sent.filter { key, _ in DayKey(key).map { $0 >= day } ?? false }
    }
}

public protocol HealthSyncMemoryStore: Sendable {
    func load(userID: String) -> HealthSyncMemory
    func save(_ memory: HealthSyncMemory, userID: String)
    func remove(userID: String)
}

/// Mémoire dans les préférences de l'app (rien de sensible : des dates et des empreintes).
public final class UserDefaultsHealthMemoryStore: HealthSyncMemoryStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ userID: String) -> String { "healthSync-\(userID)" }

    public func load(userID: String) -> HealthSyncMemory {
        guard let data = defaults.data(forKey: key(userID)),
              let memory = try? JSONDecoder().decode(HealthSyncMemory.self, from: data) else { return HealthSyncMemory() }
        return memory
    }

    public func save(_ memory: HealthSyncMemory, userID: String) {
        if let data = try? JSONEncoder().encode(memory) { defaults.set(data, forKey: key(userID)) }
    }

    public func remove(userID: String) { defaults.removeObject(forKey: key(userID)) }
}

public final class MemoryHealthMemoryStore: HealthSyncMemoryStore, @unchecked Sendable {
    private let lock = NSLock()
    private var memories: [String: HealthSyncMemory] = [:]

    public init() {}

    public func load(userID: String) -> HealthSyncMemory { lock.withLock { memories[userID] ?? HealthSyncMemory() } }
    public func save(_ memory: HealthSyncMemory, userID: String) { lock.withLock { memories[userID] = memory } }
    public func remove(userID: String) { lock.withLock { memories[userID] = nil } }
}

/// La synchro Apple Santé d'un compte : activée par l'utilisateur, lancée au démarrage, au retour dans l'app,
/// quand Santé signale une donnée nouvelle (observation, livraison en arrière-plan), ou à la demande.
/// `minimumInterval` n'est qu'un anti-rafale entre deux tentatives automatiques : un signal de Santé passe outre.
@MainActor
@Observable
public final class HealthSyncController {
    public enum State: Equatable, Sendable {
        case idle
        case syncing
        /// Terminé : nombre de journées envoyées (0 = rien de nouveau).
        case done(sentDays: Int)
        case failed(APIError)
        /// Santé n'existe pas sur cet appareil.
        case unavailable
    }

    public private(set) var state: State = .idle
    public private(set) var memory = HealthSyncMemory()
    public private(set) var userID: String?
    /// Santé a signalé une donnée nouvelle, ou la dernière tentative a échoué : la prochaine synchro
    /// automatique part sans attendre l'anti-rafale.
    public private(set) var changePending = false
    /// La dernière tentative a échoué à cette date (nil : la dernière s'est bien passée).
    public private(set) var lastFailureAt: Date?
    /// Augmente après chaque envoi qui a fait partir au moins une journée : les écrans se rechargent.
    public private(set) var deliveries = 0
    /// Début de la dernière tentative (succès ou échec), pour l'anti-rafale. En mémoire seulement :
    /// un lancement de l'app synchronise toujours.
    private var lastAttemptAt: Date?
    public let minimumInterval: TimeInterval
    private let source: any HealthDataSource
    private let store: any HealthSyncMemoryStore
    private let now: @Sendable () -> Date

    public init(source: any HealthDataSource, store: any HealthSyncMemoryStore,
                minimumInterval: TimeInterval = 60, now: @escaping @Sendable () -> Date = { Date() }) {
        self.source = source
        self.store = store
        self.minimumInterval = minimumInterval
        self.now = now
        if !source.isAvailable { state = .unavailable }
    }

    public var isAvailable: Bool { source.isAvailable }
    public var isEnabled: Bool { memory.enabled }
    public var lastSyncAt: Date? { memory.lastSyncAt }
    public var isSyncing: Bool { state == .syncing }

    /// Le compte connecté (nil : déconnecté, plus rien ne part).
    public func configure(userID: String?) {
        guard userID != self.userID else { return }
        self.userID = userID
        memory = userID.map(store.load(userID:)) ?? HealthSyncMemory()
        lastAttemptAt = nil
        lastFailureAt = nil
        changePending = false
        if source.isAvailable { state = .idle }
    }

    /// Santé a reçu ou effacé des pas ou une pesée (observation HealthKit) : synchro due tout de suite.
    public func healthDataChanged() {
        changePending = true
    }

    /// Active : demande l'accès à Santé (seulement maintenant), puis synchronise.
    public func enable(timeZone: TimeZone, using reader: CachingReader) async {
        guard let userID, source.isAvailable else { return }
        do {
            try await source.requestAuthorization()
        } catch {
            state = .failed(APIError(kind: .forbidden, detail: String(describing: error)))
            return
        }
        memory.enabled = true
        store.save(memory, userID: userID)
        await sync(timeZone: timeZone, using: reader, force: true)
    }

    /// Désactive et oublie ce qui a été envoyé (une réactivation repart d'un mois en arrière).
    public func disable() {
        guard let userID else { return }
        memory = HealthSyncMemory()
        store.save(memory, userID: userID)
        state = .idle
    }

    /// Vrai si une synchro automatique est due : jamais tentée depuis le lancement, signal de Santé ou
    /// échec à rattraper, ou dernière tentative plus vieille que l'anti-rafale.
    public func isDue(at date: Date) -> Bool {
        guard memory.enabled, userID != nil, source.isAvailable else { return false }
        if changePending { return true }
        guard let last = lastAttemptAt else { return true }
        return date.timeIntervalSince(last) >= minimumInterval
    }

    /// Synchro automatique (lancement, retour au premier plan) : seulement si due.
    public func syncIfNeeded(timeZone: TimeZone, using reader: CachingReader) async {
        guard isDue(at: now()) else { return }
        await sync(timeZone: timeZone, using: reader, force: false)
    }

    /// Relit la période utile, envoie les journées nouvelles ou changées, lot par lot.
    public func sync(timeZone: TimeZone, using reader: CachingReader, force: Bool) async {
        guard let userID, memory.enabled, source.isAvailable, state != .syncing else { return }
        if !force, !isDue(at: now()) { return }
        state = .syncing
        let startedAt = now()
        lastAttemptAt = startedAt
        changePending = false
        var working = memory
        let window = HealthSyncPlanner.window(lastSync: working.lastSyncAt, now: startedAt, timeZone: timeZone)
        let from = HealthSyncPlanner.startOfDay(window.lowerBound, timeZone: timeZone)
        do {
            async let stepsRead = source.dailySteps(from: from, to: startedAt, timeZone: timeZone)
            async let weightsRead = source.weights(from: from, to: startedAt)
            let (steps, weights) = try await (stepsRead, weightsRead)
            let read = HealthSyncPlanner.entries(steps: steps, weights: weights, window: window, timeZone: timeZone)
            let entries = HealthSyncPlanner.withRemovals(read, window: window, memory: working)
            let toSend = HealthSyncPlanner.unsent(entries, memory: working)
            var sentDays = 0
            for batch in HealthIngestPayload(entries: toSend).batches(maxEntries: HealthSyncPlanner.batchSize) {
                guard stillWanted(for: userID) else { return }
                _ = try await reader.sendLive(Endpoints.ingestAppleHealth(batch))
                for entry in batch.entries { working.sent[entry.date.rawValue] = HealthSyncPlanner.digest(entry) }
                sentDays += batch.entries.count
                guard stillWanted(for: userID) else { return }
                store.save(working, userID: userID)
                memory = working
            }
            guard stillWanted(for: userID) else { return }
            working.lastSyncAt = startedAt
            working.prune(before: DayKey(date: startedAt, timeZone: timeZone).adding(days: -HealthSyncPlanner.maxDays * 2))
            store.save(working, userID: userID)
            // Le compte a pu changer pendant l'envoi : on ne touche plus à l'état affiché dans ce cas.
            guard self.userID == userID else { return }
            memory = working
            lastFailureAt = nil
            if sentDays > 0 { deliveries += 1 }
            state = .done(sentDays: sentDays)
        } catch {
            guard self.userID == userID else { return }
            let apiError = (error as? APIError) ?? APIError(kind: .transport, detail: String(describing: error))
            // Rien n'est daté : la synchro reste due, et la prochaine occasion la retente.
            lastFailureAt = startedAt
            changePending = true
            state = .failed(apiError)
        }
    }

    /// Faux si l'utilisateur a changé de compte ou coupé la synchro pendant l'envoi : on s'arrête sans rien écrire.
    private func stillWanted(for userID: String) -> Bool {
        guard self.userID == userID, memory.enabled else {
            if self.userID == userID { state = .idle }
            return false
        }
        return true
    }
}
