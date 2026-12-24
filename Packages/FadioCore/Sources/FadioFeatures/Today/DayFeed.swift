import Foundation

/// Une ligne du fil de la journée.
public enum DayFeedItem: Equatable, Hashable, Identifiable, Sendable {
    case meal(id: String, slotKey: String?, name: String?, kcal: Double?, itemCount: Int)
    /// Un moment de repas vide (proposé pour ajouter).
    case emptySlot(slotKey: String)
    case workout(id: String, name: String?, status: String?, durationSec: Double?)
    case water(liters: Double, goalLiters: Double?)
    case weight(kg: Double)
    case steps(Double, goal: Double?)
    case sleep(hours: Double)

    public var id: String {
        switch self {
        case .meal(let id, _, _, _, _): return "meal-\(id)"
        case .emptySlot(let slot): return "slot-\(slot)"
        case .workout(let id, _, _, _): return "workout-\(id)"
        case .water: return "water"
        case .weight: return "weight"
        case .steps: return "steps"
        case .sleep: return "sleep"
        }
    }
}

public enum DayFeedBuilder {
    /// Les repas dans l'ordre des moments de l'utilisateur, un moment vide pour chaque moment sans repas,
    /// puis les séances, l'eau, le poids, les pas et le sommeil tels que l'API les donne.
    public static func build(entry: DayEntry?, goals: DaySummary.Goals?, meals: [Meal], sessions: [WorkoutSession],
                             mealSlotKeys: [String], extraWaterLiters: Double = 0, weightOverride: Double? = nil) -> [DayFeedItem] {
        var items: [DayFeedItem] = []
        let order = Dictionary(uniqueKeysWithValues: mealSlotKeys.enumerated().map { ($1, $0) })
        let sortedMeals = meals.enumerated().sorted { a, b in
            let ia = a.element.mealSlotKey.flatMap { order[$0] } ?? Int.max
            let ib = b.element.mealSlotKey.flatMap { order[$0] } ?? Int.max
            return ia == ib ? a.offset < b.offset : ia < ib
        }.map(\.element)
        let logged = Set(meals.compactMap(\.mealSlotKey))
        var emitted = Set<String>()
        for slot in mealSlotKeys {
            let inSlot = sortedMeals.filter { $0.mealSlotKey == slot }
            if inSlot.isEmpty, !logged.contains(slot) {
                items.append(.emptySlot(slotKey: slot))
            }
            for meal in inSlot { items.append(mealItem(meal)); emitted.insert(meal.id.rawValue) }
        }
        for meal in sortedMeals where !emitted.contains(meal.id.rawValue) {
            items.append(mealItem(meal))
        }
        for session in sessions where session.statusValue != .cancelled {
            items.append(.workout(id: session.id, name: session.name, status: session.status, durationSec: session.durationSec))
        }
        let water = (entry?.water ?? 0) + extraWaterLiters
        if water > 0 || goals?.hydration != nil {
            items.append(.water(liters: water, goalLiters: goals?.hydration))
        }
        // Une pesée à 0 n'est pas une pesée : pas de ligne « 0 kg » dans le fil.
        if let kg = MeasuredValues.present(weightOverride ?? entry?.weight) {
            items.append(.weight(kg: kg))
        }
        if let steps = entry?.steps, steps > 0 {
            items.append(.steps(steps, goal: goals?.steps))
        }
        if let sleep = entry?.sleepHours, sleep > 0 {
            items.append(.sleep(hours: sleep))
        }
        return items
    }

    private static func mealItem(_ meal: Meal) -> DayFeedItem {
        .meal(id: meal.id.rawValue, slotKey: meal.mealSlotKey, name: meal.name, kcal: meal.totals.kcal, itemCount: meal.items.count)
    }
}

/// L'anneau d'énergie et les macros, lus tels quels dans `/days/:date`.
public struct DayEnergy: Equatable, Sendable {
    public var eaten: Double?
    public var goal: Double?
    /// Ce qui reste selon le serveur (`status.kcalIn.remaining`).
    public var remaining: Double?
    /// Bonus du jour gagné par l'activité (plan adaptatif).
    public var adaptiveBonus: Double?
    public var status: String?
    public var proteinValue: Double?
    public var proteinGoal: Double?
    public var carbsValue: Double?
    public var carbsGoal: Double?
    public var fatValue: Double?
    public var fatGoal: Double?

    public init(summary: DaySummary) {
        eaten = summary.energy?.kcalIn ?? summary.entry?.kcalIn
        goal = summary.goals?.kcalIn
        remaining = summary.status?.kcalIn?.remaining
        adaptiveBonus = summary.goals?.kcalInAdaptiveBonus
        status = summary.status?.kcalIn?.status
        proteinValue = summary.entry?.p
        proteinGoal = summary.goals?.macros?.proteinGoal
        carbsValue = summary.entry?.c
        carbsGoal = summary.goals?.macros?.carbsGoal
        fatValue = summary.entry?.f
        fatGoal = summary.goals?.macros?.fatGoal
    }

    /// Aujourd'hui, rien de noté vaut 0 (voir `EnergyBalance.started`).
    public func started(isToday: Bool) -> DayEnergy {
        guard isToday, eaten == nil else { return self }
        var copy = self
        copy.eaten = 0
        copy.remaining = remaining ?? goal
        copy.proteinValue = proteinValue ?? 0
        copy.carbsValue = carbsValue ?? 0
        copy.fatValue = fatValue ?? 0
        return copy
    }

    /// Part de l'anneau remplie (0…1), pour l'affichage seulement.
    public var fraction: Double {
        guard let eaten, let goal, goal > 0 else { return 0 }
        return min(max(eaten / goal, 0), 1)
    }

    public static func == (lhs: DayEnergy, rhs: DayEnergy) -> Bool {
        lhs.eaten == rhs.eaten && lhs.goal == rhs.goal && lhs.remaining == rhs.remaining
            && lhs.adaptiveBonus == rhs.adaptiveBonus && lhs.status == rhs.status
            && lhs.proteinValue == rhs.proteinValue && lhs.proteinGoal == rhs.proteinGoal
            && lhs.carbsValue == rhs.carbsValue && lhs.carbsGoal == rhs.carbsGoal
            && lhs.fatValue == rhs.fatValue && lhs.fatGoal == rhs.fatGoal
    }
}
