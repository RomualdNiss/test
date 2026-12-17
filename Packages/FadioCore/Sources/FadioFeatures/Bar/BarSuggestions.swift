import Foundation

/// Une puce proposée sous la barre, selon l'heure et la journée.
public enum BarSuggestion: Equatable, Hashable, Sendable {
    case logMeal(slotKey: String)
    case water(liters: Double)
    case weighIn
    case startPlanned(sessionId: String, name: String?)
    case resume(sessionId: String, name: String?)
    case camera
}

/// Une séance désignée par son id et son nom.
public struct SessionRef: Equatable, Hashable, Sendable {
    public let id: String
    public let name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

/// Ce que les suggestions savent de la journée (tout vient de l'API ou du cache).
public struct BarSuggestionInput: Equatable, Sendable {
    public var hour: Int
    public var mealSlotKeys: [String]
    public var loggedSlotKeys: Set<String>
    public var hasWeightToday: Bool
    public var waterLiters: Double?
    public var waterGoalLiters: Double?
    public var plannedSession: SessionRef?
    public var inProgressSession: SessionRef?

    public init(hour: Int, mealSlotKeys: [String] = ["breakfast", "lunch", "dinner", "snack"], loggedSlotKeys: Set<String> = [],
                hasWeightToday: Bool = false, waterLiters: Double? = nil, waterGoalLiters: Double? = nil,
                plannedSession: SessionRef? = nil, inProgressSession: SessionRef? = nil) {
        self.hour = hour
        self.mealSlotKeys = mealSlotKeys
        self.loggedSlotKeys = loggedSlotKeys
        self.hasWeightToday = hasWeightToday
        self.waterLiters = waterLiters
        self.waterGoalLiters = waterGoalLiters
        self.plannedSession = plannedSession
        self.inProgressSession = inProgressSession
    }
}

public enum MealTiming {
    /// Le moment de repas « naturel » à cette heure, parmi les moments de l'utilisateur.
    public static func slot(forHour hour: Int, among keys: [String]) -> String? {
        let preferred: [String]
        switch hour {
        case 4..<11: preferred = ["breakfast"]
        case 11..<15: preferred = ["lunch"]
        case 15..<18: preferred = ["snack", "afternoon_snack", "collation"]
        case 18..<23: preferred = ["dinner"]
        default: preferred = ["snack"]
        }
        return preferred.first { keys.contains($0) }
    }
}

public enum BarSuggestions {
    /// Quatre puces au plus, la plus utile d'abord.
    public static func make(_ input: BarSuggestionInput) -> [BarSuggestion] {
        var result: [BarSuggestion] = []
        if let live = input.inProgressSession {
            result.append(.resume(sessionId: live.id, name: live.name))
        }
        if input.hour >= 5 && input.hour < 11 && !input.hasWeightToday {
            result.append(.weighIn)
        }
        if let slot = MealTiming.slot(forHour: input.hour, among: input.mealSlotKeys), !input.loggedSlotKeys.contains(slot) {
            result.append(.logMeal(slotKey: slot))
        }
        if input.inProgressSession == nil, let planned = input.plannedSession {
            result.append(.startPlanned(sessionId: planned.id, name: planned.name))
        }
        if input.hour >= 7 && input.hour < 23 {
            result.append(.water(liters: BarParser.glassLiters))
        }
        result.append(.camera)
        return Array(result.prefix(4))
    }
}
