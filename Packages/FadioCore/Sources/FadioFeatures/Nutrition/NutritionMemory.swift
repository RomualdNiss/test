import Foundation
import Observation

// Ce que la nutrition garde sur cet iPhone : objectif de protéines par repas, liste de courses, rattrapages
// écartés, et le jeûne (synchronisé avec le compte, voir `FastingSync.swift`). Stockage injecté (UserDefaults dans l'app, mémoire dans les tests).

public protocol NutritionDeviceStoring: AnyObject, Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

public final class InMemoryNutritionStore: NutritionDeviceStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(for key: String) -> Data? { lock.withLock { values[key] } }
    public func set(_ data: Data?, for key: String) { lock.withLock { values[key] = data } }
}

/// Le stockage de l'app : UserDefaults, une clé préfixée par compte (un autre compte n'hérite de rien).
public final class UserDefaultsNutritionStore: NutritionDeviceStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults, accountID: String?) {
        self.defaults = defaults
        prefix = accountID.map { "nutrition.\($0)." } ?? "nutrition."
    }

    public func data(for key: String) -> Data? { defaults.data(forKey: prefix + key) }

    public func set(_ data: Data?, for key: String) {
        if let data {
            defaults.set(data, forKey: prefix + key)
        } else {
            defaults.removeObject(forKey: prefix + key)
        }
    }
}

// MARK: - Jeûne

public enum FastingPlan: String, Codable, CaseIterable, Sendable {
    case fourteenTen = "14:10"
    case sixteenEight = "16:8"
    case eighteenSix = "18:6"

    public var fastingHours: Double {
        switch self {
        case .fourteenTen: return 14
        case .sixteenEight: return 16
        case .eighteenSix: return 18
        }
    }

    public var eatingHours: Double { 24 - fastingHours }
}

public struct FastingSession: Codable, Hashable, Sendable {
    public var start: Date
    public var plan: FastingPlan
    public var end: Date?
    /// L'identifiant partagé avec le serveur ; `nil` pour un jeûne d'avant la synchronisation.
    public var id: UUID?

    public init(start: Date, plan: FastingPlan, end: Date? = nil, id: UUID? = nil) {
        self.start = start
        self.plan = plan
        self.end = end
        self.id = id
    }

    /// L'heure de fin visée.
    public var targetEnd: Date { start.addingTimeInterval(plan.fastingHours * 3_600) }

    /// Le temps écoulé (jusqu'à la fin si le jeûne est terminé).
    public func elapsed(at now: Date) -> TimeInterval { max((end ?? now).timeIntervalSince(start), 0) }

    /// La part du jeûne visé (0…1).
    public func progress(at now: Date) -> Double {
        min(max(elapsed(at: now) / (plan.fastingHours * 3_600), 0), 1)
    }

    public func isGoalReached(at now: Date) -> Bool { elapsed(at: now) >= plan.fastingHours * 3_600 }

    /// Heures et minutes écoulées.
    public func elapsedParts(at now: Date) -> (hours: Int, minutes: Int) {
        let minutes = Int(elapsed(at: now) / 60)
        return (minutes / 60, minutes % 60)
    }
}

// MARK: - Liste de courses

public enum ShoppingOrigin: String, Codable, Sendable {
    /// Un ingrédient de mes recettes.
    case recipe
    /// Un aliment que je mange souvent.
    case habit
    /// Ajouté à la main.
    case manual
}

public struct ShoppingItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// La quantité totale utile (recettes), en grammes.
    public var grams: Double?
    public var origin: ShoppingOrigin
    public var isChecked: Bool

    public init(id: UUID = UUID(), name: String, grams: Double? = nil, origin: ShoppingOrigin, isChecked: Bool = false) {
        self.id = id
        self.name = name
        self.grams = grams
        self.origin = origin
        self.isChecked = isChecked
    }
}

public enum ShoppingListBuilder {
    /// Les articles proposés d'après mes recettes (ingrédients additionnés) et mes aliments fréquents,
    /// sans ceux déjà dans la liste.
    public static func suggestions(recipes: [Recipe], frequent: [FoodHistoryItem], existing: [ShoppingItem],
                                   habitLimit: Int = 6) -> [ShoppingItem] {
        var known = Set(existing.map { FoodSearchRanking.normalize($0.name) })
        var order: [String] = []
        var byName: [String: (name: String, grams: Double)] = [:]
        for recipe in recipes {
            for ingredient in recipe.ingredients {
                guard let name = ingredient.name ?? ingredient.food?.name, !name.isEmpty else { continue }
                let key = FoodSearchRanking.normalize(name)
                guard !known.contains(key) else { continue }
                if byName[key] == nil { order.append(key) }
                let grams = max(ingredient.quantity ?? 0, 0)
                byName[key] = (byName[key]?.name ?? name, (byName[key]?.grams ?? 0) + grams)
            }
        }
        var result: [ShoppingItem] = order.compactMap { key in
            guard let entry = byName[key] else { return nil }
            return ShoppingItem(name: entry.name, grams: entry.grams > 0 ? entry.grams : nil, origin: .recipe)
        }
        known.formUnion(order)
        let habits = frequent.sorted { ($0.count ?? 0) > ($1.count ?? 0) }
        var added = 0
        for item in habits where added < habitLimit {
            let key = FoodSearchRanking.normalize(item.food.name)
            guard !key.isEmpty, !known.contains(key) else { continue }
            known.insert(key)
            result.append(ShoppingItem(name: item.food.name, origin: .habit))
            added += 1
        }
        return result
    }
}

// MARK: - La mémoire

@MainActor
@Observable
public final class NutritionMemory {
    /// Afficher l'objectif de protéines par repas (badge « ✓ 30 g P »).
    public private(set) var perMealProteinGoal: Bool
    public private(set) var fastingPlan: FastingPlan
    public private(set) var fasting: FastingSession?
    /// Les derniers jeûnes terminés (le plus récent d'abord).
    public private(set) var fastingHistory: [FastingSession]
    public private(set) var shopping: [ShoppingItem]
    /// Les rattrapages écartés (« jour|moment »).
    public private(set) var dismissedCatchUps: Set<String>

    /// Vrai si le serveur garde les jeûnes de ce compte (dernière réponse connue).
    public private(set) var isFastingShared: Bool
    /// Avance à chaque changement fait ici : l'app relance la synchronisation.
    public private(set) var fastingRevision = 0

    /// Les jeûnes changés ici, pas encore confiés à la file d'envoi (le plus ancien d'abord).
    @ObservationIgnored private(set) var fastingOutbox: [FastingSession]
    /// Les envois confiés à la file : tant qu'un seul attend, l'état du serveur est en retard sur le nôtre.
    @ObservationIgnored private(set) var fastingWrites: [UUID]
    @ObservationIgnored var isSyncingFasting = false
    @ObservationIgnored var needsFastingSync = false

    @ObservationIgnored private let store: NutritionDeviceStoring
    /// Le jeûne a changé (commencé, déplacé, terminé) : l'app met à jour le widget et l'écran verrouillé.
    @ObservationIgnored public var onFastingChange: (() -> Void)?
    static let historyLimit = 30

    public init(store: NutritionDeviceStoring) {
        self.store = store
        perMealProteinGoal = Self.read(Bool.self, "perMealProteinGoal", store) ?? false
        fastingPlan = Self.read(FastingPlan.self, "fastingPlan", store) ?? .sixteenEight
        var current = Self.read(FastingSession.self, "fasting", store)
        var history = Self.read([FastingSession].self, "fastingHistory", store) ?? []
        let savedOutbox = Self.read([FastingSession].self, "fastingOutbox", store)
        if savedOutbox == nil {
            // Première ouverture depuis la synchronisation : les jeûnes déjà là partiront vers le compte.
            history = history.map { NutritionMemory.identified($0) }
            current = current.map { NutritionMemory.identified($0) }
        }
        fasting = current
        fastingHistory = history
        fastingOutbox = savedOutbox ?? (Array(history.reversed()) + [current].compactMap { $0 })
        fastingWrites = Self.read([UUID].self, "fastingWrites", store) ?? []
        isFastingShared = Self.read(Bool.self, "isFastingShared", store) ?? false
        shopping = Self.read([ShoppingItem].self, "shopping", store) ?? []
        dismissedCatchUps = Set(Self.read([String].self, "dismissedCatchUps", store) ?? [])
        if savedOutbox == nil {
            if let current { write(current, "fasting") }
            if !history.isEmpty { write(history, "fastingHistory") }
            write(fastingOutbox, "fastingOutbox")
        }
    }

    private static func identified(_ session: FastingSession) -> FastingSession {
        var session = session
        if session.id == nil { session.id = UUID() }
        return session
    }

    // Objectif par repas

    public func setPerMealProteinGoal(_ on: Bool) {
        perMealProteinGoal = on
        write(on, "perMealProteinGoal")
    }

    // Jeûne

    public func setFastingPlan(_ plan: FastingPlan) {
        fastingPlan = plan
        write(plan, "fastingPlan")
        if var current = fasting {
            current.plan = plan
            fasting = current
            write(current, "fasting")
            queueFasting(current)
        }
        onFastingChange?()
    }

    public func startFast(at date: Date) {
        let session = FastingSession(start: date, plan: fastingPlan, id: UUID())
        fasting = session
        write(session, "fasting")
        queueFasting(session)
        onFastingChange?()
    }

    /// Change l'heure de début (jamais dans le futur).
    public func changeFastStart(to date: Date, now: Date) {
        guard var current = fasting else { return }
        current.start = min(date, now)
        fasting = current
        write(current, "fasting")
        queueFasting(current)
        onFastingChange?()
    }

    /// Termine le jeûne en cours et le garde dans l'historique.
    @discardableResult
    public func endFast(at date: Date) -> FastingSession? {
        guard var current = fasting else { return nil }
        current.end = max(date, current.start)
        fastingHistory.insert(current, at: 0)
        if fastingHistory.count > Self.historyLimit { fastingHistory.removeLast(fastingHistory.count - Self.historyLimit) }
        fasting = nil
        write(fastingHistory, "fastingHistory")
        store.set(nil, for: "fasting")
        queueFasting(current)
        onFastingChange?()
        return current
    }

    /// Le dernier état d'un jeûne suffit : il remplace celui qui attendait.
    private func queueFasting(_ session: FastingSession) {
        fastingOutbox.removeAll { $0.id == session.id }
        fastingOutbox.append(session)
        write(fastingOutbox, "fastingOutbox")
        fastingRevision += 1
    }

    /// `session` est confié à la file ; un changement arrivé entre-temps reste à envoyer.
    func removeFromFastingOutbox(_ session: FastingSession) {
        fastingOutbox.removeAll { $0 == session }
        write(fastingOutbox, "fastingOutbox")
    }

    func setFastingWrites(_ ids: [UUID]) {
        guard ids != fastingWrites else { return }
        fastingWrites = ids
        write(ids, "fastingWrites")
    }

    func setFastingShared(_ shared: Bool) {
        guard shared != isFastingShared else { return }
        isFastingShared = shared
        write(shared, "isFastingShared")
    }

    /// Reprend l'état du compte (un autre appareil a pu commencer ou terminer un jeûne).
    func applyFasting(_ server: [FastingSession]) {
        let before = FastingState(current: fasting, history: fastingHistory, plan: fastingPlan)
        let after = before.merged(with: server, limit: Self.historyLimit)
        guard after != before else { return }
        fasting = after.current
        fastingHistory = after.history
        fastingPlan = after.plan
        if let current = after.current {
            write(current, "fasting")
        } else {
            store.set(nil, for: "fasting")
        }
        write(after.history, "fastingHistory")
        write(after.plan, "fastingPlan")
        if after.current != before.current || after.plan != before.plan { onFastingChange?() }
    }

    // Liste de courses

    public func addShopping(name: String, grams: Double? = nil, origin: ShoppingOrigin = .manual) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let key = FoodSearchRanking.normalize(clean)
        guard !shopping.contains(where: { FoodSearchRanking.normalize($0.name) == key }) else { return }
        shopping.append(ShoppingItem(name: clean, grams: grams, origin: origin))
        write(shopping, "shopping")
    }

    public func addShopping(_ items: [ShoppingItem]) {
        for item in items { addShopping(name: item.name, grams: item.grams, origin: item.origin) }
    }

    public func toggleShopping(_ id: UUID) {
        guard let index = shopping.firstIndex(where: { $0.id == id }) else { return }
        shopping[index].isChecked.toggle()
        write(shopping, "shopping")
    }

    public func removeShopping(_ id: UUID) {
        shopping.removeAll { $0.id == id }
        write(shopping, "shopping")
    }

    public func clearCheckedShopping() {
        shopping.removeAll(where: \.isChecked)
        write(shopping, "shopping")
    }

    // Rattrapage

    public func dismissCatchUp(day: DayKey, slotKey: String) {
        dismissedCatchUps.insert(CatchUp.key(day: day, slotKey: slotKey))
        // On ne garde que les 60 derniers (une poignée de jours suffit).
        write(Array(dismissedCatchUps.sorted().suffix(60)), "dismissedCatchUps")
    }

    // Stockage

    /// Une valeur toujours dans un objet JSON (pas de fragment nu comme `true`).
    private struct Box<Value: Codable>: Codable {
        let value: Value
    }

    private func write<T: Codable>(_ value: T, _ key: String) {
        store.set(try? JSONEncoder().encode(Box(value: value)), for: key)
    }

    private static func read<T: Codable>(_ type: T.Type, _ key: String, _ store: NutritionDeviceStoring) -> T? {
        guard let data = store.data(for: key) else { return nil }
        return (try? JSONDecoder().decode(Box<T>.self, from: data))?.value
    }
}
