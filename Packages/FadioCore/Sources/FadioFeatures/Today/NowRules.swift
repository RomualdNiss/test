import Foundation

/// La seule chose à faire maintenant, montrée en haut d'Aujourd'hui.
public enum NowItem: Equatable, Hashable, Sendable {
    /// Une séance est en cours (sur cet iPhone ou un autre).
    case resumeWorkout(SessionRef)
    /// Un brouillon préparé par ChatGPT attend d'être relu.
    case reviewDraft(id: String)
    /// Pesée du matin.
    case weighIn
    /// Le repas du moment n'est pas noté.
    case logMeal(slotKey: String)
    /// La séance prévue aujourd'hui n'est pas faite.
    case plannedWorkout(SessionRef)
    /// L'eau est en retard sur la journée ; `remainingLiters` vient de l'API si elle le donne.
    case drinkWater(remainingLiters: Double?)
    /// Une incohérence repérée dans les données.
    case dataIssue(id: String, title: String?)
    /// Le bilan de la semaine passée est prêt (le lundi).
    case weeklyInsight(id: String, periodStart: DayKey?)
    /// Rien d'urgent, et la récupération du jour n'est pas notée : l'occasion de le faire.
    case logRecovery
    /// Rien d'urgent : la journée est sur les rails.
    case allDone
}

/// Ce que les règles savent de la journée. Tout vient de l'API (ou du cache) : rien n'est recalculé.
public struct NowInput: Equatable, Sendable {
    public var hour: Int
    /// 1 = lundi … 7 = dimanche.
    public var isoWeekday: Int
    public var inProgress: SessionRef?
    public var planned: SessionRef?
    public var pendingDraftIDs: [String]
    public var hasWeightToday: Bool
    public var mealSlotKeys: [String]
    public var loggedSlotKeys: Set<String>
    public var waterLiters: Double?
    public var waterGoalLiters: Double?
    /// `remaining` du statut d'hydratation de `/days/:date`, s'il est donné.
    public var waterRemainingLiters: Double?
    public var hydrationOnTarget: Bool
    public var openIssues: [DataQualityIssue]
    public var latestWeeklyInsight: Insight?
    public var seenInsightIDs: Set<String>
    /// Le ressenti du jour est noté (les heures de sommeil d'Apple Santé ne comptent pas : personne ne les a notées).
    public var hasRecovery: Bool

    public init(hour: Int, isoWeekday: Int, inProgress: SessionRef? = nil, planned: SessionRef? = nil,
                pendingDraftIDs: [String] = [], hasWeightToday: Bool = false,
                mealSlotKeys: [String] = ["breakfast", "lunch", "dinner", "snack"], loggedSlotKeys: Set<String> = [],
                waterLiters: Double? = nil, waterGoalLiters: Double? = nil, waterRemainingLiters: Double? = nil,
                hydrationOnTarget: Bool = false, openIssues: [DataQualityIssue] = [], latestWeeklyInsight: Insight? = nil,
                seenInsightIDs: Set<String> = [], hasRecovery: Bool = true) {
        self.hour = hour
        self.isoWeekday = isoWeekday
        self.inProgress = inProgress
        self.planned = planned
        self.pendingDraftIDs = pendingDraftIDs
        self.hasWeightToday = hasWeightToday
        self.mealSlotKeys = mealSlotKeys
        self.loggedSlotKeys = loggedSlotKeys
        self.waterLiters = waterLiters
        self.waterGoalLiters = waterGoalLiters
        self.waterRemainingLiters = waterRemainingLiters
        self.hydrationOnTarget = hydrationOnTarget
        self.openIssues = openIssues
        self.latestWeeklyInsight = latestWeeklyInsight
        self.seenInsightIDs = seenInsightIDs
        self.hasRecovery = hasRecovery
    }
}

/// Les règles de la carte « Maintenant », dans l'ordre de priorité.
public enum NowRules {
    /// L'eau attendue à cette heure : l'objectif réparti de 8 h à 21 h (rythme d'affichage, pas un calcul de l'API).
    public static func expectedWater(goal: Double, hour: Int) -> Double {
        let start = 8.0, end = 21.0
        let progress = min(max((Double(hour) - start) / (end - start), 0), 1)
        return goal * progress
    }

    /// Une demi-heure d'écart (un verre) est tolérée avant de rappeler l'eau.
    public static let waterTolerance = 0.25

    /// Les sévérités qui justifient d'interrompre l'accueil.
    static let urgentSeverities: Set<String> = ["critical", "high", "error"]

    public static func pick(_ input: NowInput) -> NowItem {
        if let live = input.inProgress { return .resumeWorkout(live) }
        if let draft = input.pendingDraftIDs.first { return .reviewDraft(id: draft) }
        if (5..<11).contains(input.hour) && !input.hasWeightToday { return .weighIn }
        if let slot = MealTiming.slot(forHour: input.hour, among: input.mealSlotKeys),
           (6..<23).contains(input.hour), !input.loggedSlotKeys.contains(slot) {
            return .logMeal(slotKey: slot)
        }
        if let planned = input.planned, (6..<22).contains(input.hour) { return .plannedWorkout(planned) }
        if !input.hydrationOnTarget, let goal = input.waterGoalLiters, goal > 0 {
            let drunk = input.waterLiters ?? 0
            if drunk + waterTolerance < expectedWater(goal: goal, hour: input.hour) {
                return .drinkWater(remainingLiters: input.waterRemainingLiters)
            }
        }
        // Une incohérence ne prend la carte « Maintenant » que si elle est grave et que l'utilisateur peut la
        // corriger. Les autres restent discrètes (pastille sur le widget, badge du panneau) ; une synchro en
        // retard ou une suggestion ne sont jamais une alerte.
        let urgent = input.openIssues.first { $0.isUserFacing && Self.urgentSeverities.contains($0.severity ?? "") }
        if let issue = urgent { return .dataIssue(id: issue.id, title: issue.title) }
        if input.isoWeekday == 1, let insight = input.latestWeeklyInsight, !input.seenInsightIDs.contains(insight.id) {
            return .weeklyInsight(id: insight.id, periodStart: insight.periodStart.flatMap { DayKey(String($0.prefix(10))) })
        }
        return input.hasRecovery ? .allDone : .logRecovery
    }
}
