import Foundation

/// Ce que l'iPhone retient pour le domaine Aujourd'hui (UserDefaults dans l'app, mémoire dans les tests).
public protocol TodayMemoryStoring: AnyObject, Sendable {
    func strings(for key: String) -> [String]
    func set(_ values: [String], for key: String)
    func flag(_ key: String) -> Bool
    func setFlag(_ value: Bool, for key: String)
}

public final class InMemoryTodayStore: TodayMemoryStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var lists: [String: [String]] = [:]
    private var flags: [String: Bool] = [:]

    public init() {}

    public func strings(for key: String) -> [String] { lock.withLock { lists[key] ?? [] } }
    public func set(_ values: [String], for key: String) { lock.withLock { lists[key] = values } }
    public func flag(_ key: String) -> Bool { lock.withLock { flags[key] ?? false } }
    public func setFlag(_ value: Bool, for key: String) { lock.withLock { flags[key] = value } }
}

/// La mémoire du domaine : bilans vus, brouillons ChatGPT en attente, déblocages déjà célébrés.
@MainActor
public final class TodayMemory {
    private let store: TodayMemoryStoring
    /// Au plus tant d'identifiants gardés par liste.
    static let limit = 200

    public init(store: TodayMemoryStoring) {
        self.store = store
    }

    // Bilans
    public var seenInsightIDs: Set<String> { Set(store.strings(for: "seenInsights")) }
    public func markInsightSeen(_ id: String) { append(id, to: "seenInsights") }

    // Récupération : les jours où le check-in a été fait ici (même s'il ne contenait que des heures de sommeil).
    public func hasLoggedRecovery(on day: DayKey) -> Bool { store.strings(for: "recoveryDays").contains(day.rawValue) }
    public func markRecoveryLogged(on day: DayKey) { append(day.rawValue, to: "recoveryDays") }

    // Brouillons ChatGPT
    public var pendingDraftIDs: [String] { store.strings(for: "pendingDrafts") }
    public func addPendingDraft(_ id: String) { append(id, to: "pendingDrafts") }
    public func removePendingDraft(_ id: String) {
        store.set(store.strings(for: "pendingDrafts").filter { $0 != id }, for: "pendingDrafts")
    }

    // Célébrations
    public var seenUnlockIDs: Set<String> { Set(store.strings(for: "seenUnlocks")) }
    public var celebrationsInitialized: Bool { store.flag("celebrationsInitialized") }
    public func markCelebrated(_ ids: [String]) {
        for id in ids { append(id, to: "seenUnlocks") }
        store.setFlag(true, for: "celebrationsInitialized")
    }

    private func append(_ id: String, to key: String) {
        var values = store.strings(for: key)
        guard !values.contains(id) else { return }
        values.append(id)
        if values.count > Self.limit { values.removeFirst(values.count - Self.limit) }
        store.set(values, for: key)
    }
}

/// Choisit le déblocage à célébrer : un seul, jamais deux fois.
public enum CelebrationPicker {
    /// Au tout premier passage, rien n'est célébré : on retient l'existant (pas d'avalanche de vieux badges).
    /// Ensuite, le plus ancien déblocage pas encore vu, s'il date de moins de `maxAgeDays` jours.
    public static func next(unlocks: [BadgeUnlock], seen: Set<String>, initialized: Bool, now: Date,
                            maxAgeDays: Double = 7) -> (celebrate: BadgeUnlock?, markSeen: [String], others: Int) {
        guard initialized else { return (nil, unlocks.map(\.id), 0) }
        let unseen = unlocks.filter { !seen.contains($0.id) }
        let fresh = unseen.filter { unlock in
            guard let date = unlock.unlockedAt.flatMap(parseDate) else { return true }
            return now.timeIntervalSince(date) <= maxAgeDays * 86_400
        }
        let stale = unseen.filter { u in !fresh.contains { $0.id == u.id } }.map(\.id)
        let ordered = fresh.sorted { ($0.unlockedAt ?? "") < ($1.unlockedAt ?? "") }
        guard let first = ordered.first else { return (nil, stale, 0) }
        // Une rafale (historique importé, nouveaux badges au catalogue) : une seule célébration pour toutes,
        // la plus rare en vedette. En dessous, chaque déblocage garde son moment.
        if let start = first.unlockedAt.flatMap(parseDate) {
            let burst = ordered.filter { unlock in
                guard let date = unlock.unlockedAt.flatMap(parseDate) else { return false }
                return date.timeIntervalSince(start) <= burstSeconds
            }
            if burst.count > burstLimit {
                let star = burst.enumerated().max { lhs, rhs in
                    let a = rank(lhs.element), b = rank(rhs.element)
                    return a != b ? a < b : lhs.offset > rhs.offset
                }?.element ?? first
                return (star, stale + burst.map(\.id), burst.count - 1)
            }
        }
        return (first, stale + [first.id], 0)
    }

    /// Au-delà de ce nombre de déblocages dans la même minute, on les fête ensemble.
    static let burstLimit = 3
    static let burstSeconds: TimeInterval = 60

    private static func rank(_ unlock: BadgeUnlock) -> Int {
        unlock.tierValue.flatMap { BadgeTier.allCases.firstIndex(of: $0) } ?? -1
    }

    static func parseDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        if let day = DayKey(String(text.prefix(10))) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        }
        return nil
    }
}
