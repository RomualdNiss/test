import Foundation
import Observation

/// Le détail d'un plan, ligne à ligne : d'où vient la dépense, puis ce qu'on enlève ou ajoute.
/// Aucun chiffre n'est calculé ici, sauf l'écart entre l'apport et la dépense, tous deux du serveur.
public struct PlanBreakdown: Equatable, Sendable {
    public enum Term: Equatable, Sendable {
        case rest
        case gestures
        case job
        case steps(Int)
        case sessions(perWeek: Double, kcalEach: Double)
        /// Une activité donnée d'un bloc (niveau Facile, ou fixée à la main sur le site).
        case activity
        /// L'écart mesuré sur les pesées, appliqué par la personne sur le site.
        case adjustment
        case digestion
    }

    public struct Line: Equatable, Sendable {
        public let term: Term
        public let kcal: Double
    }

    public let lines: [Line]
    public let spent: Double
    public let intake: Double
    /// Négatif en perte, positif en prise.
    public var gap: Double { intake - spent }
    /// Le rythme que l'apport donne vraiment (kg par semaine, sans signe).
    public let weeklyKg: Double?

    public init?(_ plan: GoalPlanPreview.Plan?) {
        guard let plan, let spent = plan.tdee, let intake = plan.settingsPatch?.kcalInGoal ?? plan.kcalInGoal else { return nil }
        self.spent = spent
        self.intake = intake
        weeklyKg = plan.effectiveWeeklyKg.map(abs)
        guard let energy = plan.energy, let rest = energy.bmr else {
            lines = []
            return
        }
        var lines = [Line(term: .rest, kcal: rest)]
        func add(_ term: Term, _ kcal: Double?) {
            if let kcal, kcal != 0 { lines.append(Line(term: term, kcal: kcal)) }
        }
        if let nap = energy.napKcal, nap > 0 {
            add(.activity, nap)
        } else {
            // Un serveur plus ancien ne sépare pas le poste des petits gestes : tout est « vie quotidienne ».
            let gestures = energy.gesturesKcal ?? 0, job = energy.jobKcal ?? 0
            if gestures + job > 0 {
                add(.gestures, gestures)
                add(.job, job)
            } else {
                add(.job, energy.dailyMovement)
            }
            let steps = energy.stepsKcal ?? 0, sessions = energy.sessionsKcal ?? 0
            if let active = energy.activeKcal, abs(active - steps - sessions) > 1 {
                add(.activity, active)
            } else {
                add(.steps(Int((energy.stepGoal ?? 0).rounded())), steps)
                add(.sessions(perWeek: energy.sessionsPerWeek ?? 0, kcalEach: energy.kcalPerSession ?? 0), sessions)
            }
            add(.adjustment, energy.measuredAdjustment)
        }
        add(.digestion, plan.tef)
        self.lines = lines
    }
}

/// Ce que le serveur dit d'un brouillon qu'il refuse, sans jamais montrer ses codes.
public enum PlanProblem: String, CaseIterable, Sendable {
    case bodyIncomplete = "body-incomplete"
    case targetWrongSide = "target-wrong-side"
    case targetTooLow = "target-too-low"
    case loseMinor = "lose-minor"
    case dateMissing = "date-missing"
    case datePast = "date-past"
    case dateNeedsTarget = "date-needs-target"
    case paceMissing = "pace-missing"
    case paceTooFast = "pace-too-fast"
    case stepsTooLow = "steps-min"
    case caloriesTooLow = "kcal-min"
    case caloriesTooHigh = "kcal-max"
    case sessionsOutOfBounds = "sessions-bounds"
    /// Un réglage avancé du site, ou un code que cette version ne connaît pas.
    case other
}

/// Ce qu'il faut savoir d'un plan accepté.
public enum PlanNotice: String, CaseIterable, Sendable {
    case intakeFloor = "kcal-floor"
    case manualContradicts = "manual-contradicts"
    case manualUnbalanced = "manual-unbalanced"
    case macrosExceed = "macro-floors-exceed"
    case targetReached = "target-reached"
    case targetFar = "target-far"
    case targetHigh = "target-high"
    case paceAggressive = "pace-aggressive"
}

extension GoalPlanPreview {
    /// Les problèmes qui empêchent d'enregistrer, chacun une fois.
    public var problems: [PlanProblem] {
        var seen: [PlanProblem] = []
        for (_, message) in issueMessages() where !message.isEmpty {
            let problem = PlanProblem(rawValue: message) ?? .other
            if !seen.contains(problem) { seen.append(problem) }
        }
        // « Aucun plan » n'explique rien quand on sait déjà pourquoi.
        if seen.count > 1 { seen.removeAll { $0 == .other } }
        return seen
    }

    public var notices: [PlanNotice] {
        let codes = (plan?.warnings ?? []) + (pace?.warnings ?? [])
        return PlanNotice.allCases.filter { codes.contains($0.rawValue) }
    }

    /// Le jour d'arrivée que l'apport retenu donne vraiment.
    public var arrival: DayKey? { plan?.effectiveTargetDay ?? pace?.etaDay }

    /// Le plus bas qu'on peut fixer à la main, aux 50 kcal du dessus (le pas de la roulette).
    public var minimumManualKcal: Double? { plan?.minManualKcalIn.map { ($0 / 50).rounded(.up) * 50 } }

    public var kcalIn: Double? { plan?.settingsPatch?.kcalInGoal ?? plan?.kcalInGoal }
}

/// Un rythme proposé, avec son vrai coût et sa vraie date.
public struct PaceOffer: Equatable, Sendable, Identifiable {
    public let weeklyKg: Double
    public let kcalIn: Double
    public let arrival: DayKey?
    public var id: Double { weeklyKg }

    /// `nil` quand le rythme n'est pas tenable : le plancher de l'apport le ralentirait.
    public init?(weeklyKg: Double, preview: GoalPlanPreview) {
        guard preview.canSave, let kcal = preview.kcalIn, !preview.notices.contains(.intakeFloor) else { return nil }
        self.weeklyKg = weeklyKg
        kcalIn = kcal
        arrival = preview.arrival
    }
}

/// Les cartes de rythme : un aperçu du serveur par rythme proposé.
@MainActor
@Observable
public final class PaceOffersModel {
    public enum State: Equatable, Sendable {
        case idle
        case loading
        case loaded
        case failed(APIError)
    }

    public private(set) var state: State = .idle
    /// Gardées pendant un nouveau calcul, pour que l'écran ne saute pas.
    public private(set) var offers: [PaceOffer] = []
    /// Vrai quand un rythme a été écarté parce qu'il ferait manger trop peu.
    public private(set) var hidesTooFast = false
    /// Pourquoi aucun rythme n'est possible, quand ce n'est pas une question de vitesse.
    public private(set) var problem: PlanProblem?
    private var request = 0

    public init() {}

    /// `draft` donne le brouillon pour un rythme ; `fetch` demande son aperçu au serveur.
    public func load(paces: [Double], draft: (Double) -> GoalPlanDraft?,
                     fetch: (GoalPlanDraft) async throws -> GoalPlanPreview) async {
        request += 1
        let current = request
        let drafts = paces.compactMap { pace in draft(pace).map { (pace, $0) } }
        guard !drafts.isEmpty else {
            state = .idle
            offers = []
            hidesTooFast = false
            problem = nil
            return
        }
        state = .loading
        do {
            var found: [PaceOffer] = []
            var tooFast = false
            var blocking: PlanProblem?
            for (pace, draft) in drafts {
                let preview = try await fetch(draft)
                if let offer = PaceOffer(weeklyKg: pace, preview: preview) { found.append(offer) }
                if preview.notices.contains(.intakeFloor) || preview.problems.contains(.paceTooFast) { tooFast = true }
                if !preview.canSave, blocking == nil { blocking = preview.problems.first ?? .other }
            }
            // Une réponse pour des réglages dépassés ne remplace pas les bonnes.
            guard current == request, !Task.isCancelled else { return }
            offers = found
            hidesTooFast = tooFast
            problem = found.isEmpty ? blocking : nil
            state = .loaded
        } catch {
            guard current == request, !Task.isCancelled else { return }
            state = .failed(error.settingsAPIError)
        }
    }

    public func clear() {
        request += 1
        offers = []
        hidesTooFast = false
        problem = nil
        state = .idle
    }
}
