import Foundation
import Observation

/// L'objectif et le plan : le cap (perdre, maintenir, prendre), le rythme, les pas, les calories.
/// Chaque réglage est montré tel que le serveur le calcule (`/goal-plan/preview`, en ligne) ; rien n'est recalculé ici.
/// Le corps et l'activité s'y règlent aussi, avec les mêmes questions qu'à l'inscription : tout part ensemble.
@MainActor
@Observable
public final class GoalPlanEditorModel {
    public enum PaceMode: String, CaseIterable, Sendable { case weekly, date }

    public struct Form: Equatable, Sendable {
        public var goalType: GoalType = .maintain
        public var targetWeightKg: Double = 70
        public var paceMode: PaceMode = .weekly
        public var weeklyKg: Double = 0.5
        public var targetDate: DayKey?
        public var stepGoal: Int = 8000
        public var calorieMode: CalorieMode = .auto
        public var manualKcalIn: Double = 2000
        /// Les macros au poids et au cap ; sinon, la répartition déjà enregistrée.
        public var suggestedMacros = false
        // Le corps et l'activité (`nil` = pas renseigné).
        public var sex: Sex?
        public var birthDate: DayKey?
        public var heightCm: Double?
        public var currentWeightKg: Double?
        public var activityLevel: ActivityLevel?
        public var sessionsPerWeek: Int?

        public init() {}
    }

    public enum Field: String, Sendable { case goalType, targetWeightKg, weeklyKg, targetDate, stepGoal, manualKcalIn }

    public enum Issue: String, Equatable, Sendable {
        /// Perdre vers un poids plus haut, ou prendre vers un poids plus bas.
        case targetWrongSide
        /// Sous le poids minimum pour sa taille (`minimumTargetKg`).
        case targetTooLow
        /// Pas de perte de poids avant 18 ans.
        case tooYoungToLose
        case outOfRange
        case dateInPast
        /// Plus vite que ce qui est accepté (`PlanRules.maximumWeeklyKg`).
        case tooFast
        /// Avant le jour le plus proche possible (`earliestTargetDay`).
        case dateTooSoon
    }

    /// L'aperçu calculé par le serveur.
    public enum PreviewState: Equatable, Sendable {
        case idle
        case loading
        case loaded(GoalPlanPreview)
        /// Pas de réseau : l'aperçu (et donc l'enregistrement) attendent.
        case offline
        case failed(APIError)
    }

    public enum RefreshState: Equatable, Sendable {
        case idle
        case checking
        /// Ce que le rafraîchissement changerait (essai à blanc).
        case proposal(GoalPlanRefreshResult)
        case applying
        case applied(GoalPlanRefreshResult)
        case failed(APIError)
    }

    public static let paceOptions: [Double] = PlanRules.paces

    /// Les rythmes proposés, avec celui déjà choisi ailleurs (0,3 kg sur le site) : on ne le retire pas.
    public static func paceOptions(including current: Double) -> [Double] {
        paceOptions.contains(current) ? paceOptions : (paceOptions + [current]).sorted()
    }

    public static let weightRange: ClosedRange<Double> = 30...300
    public static let stepRange: ClosedRange<Int> = PlanRules.stepRange.lowerBound...50_000
    public static let kcalRange: ClosedRange<Double> = 1000...6000

    public var form = Form()
    public private(set) var original = Form()
    /// Le poids actuel connu, pour vérifier le sens de l'objectif.
    public var currentWeightKg: Double? { form.currentWeightKg }
    /// Vrai quand le poids suit la dernière pesée : il se change en se pesant, pas ici.
    public let weightFollowsJournal: Bool
    /// Vrai pour un compte dont les calories n'ont jamais été calculées (3 200 kcal d'usine, aucune macro).
    public private(set) var neverPlanned = false
    public private(set) var settings: Loadable<UserSettings> = .idle
    public private(set) var history: Loadable<GoalHistory> = .idle
    public private(set) var preview: PreviewState = .idle
    /// Le plancher d'un apport fixé à la main, tel que le serveur l'a donné. Gardé pendant un nouveau calcul.
    public private(set) var minimumManualKcal: Double?
    public private(set) var refresh: RefreshState = .idle
    public private(set) var isSaving = false
    public private(set) var saveErrors = ServerFormErrors()
    public private(set) var lastSaved: GoalPlanSaveResult?
    public let today: DayKey

    public init(profile: UserProfile?, today: DayKey) {
        self.today = today
        var form = Form()
        // Un poids à 0 en base n'est pas un poids (il fausserait « cible du mauvais côté »).
        let current = MeasuredValues.present(profile?.currentWeightKg)
        form.currentWeightKg = current
        if let value = profile?.sexValue, value != .unknown { form.sex = value }
        form.birthDate = profile?.birthDay
        form.heightCm = MeasuredValues.present(profile?.heightCm)
        form.activityLevel = profile?.activityLevelValue
        form.sessionsPerWeek = profile?.trainingDaysPerWeek
        weightFollowsJournal = profile?.weightFollowsJournal ?? false
        if let goal = profile?.goalTypeValue { form.goalType = goal }
        form.targetWeightKg = MeasuredValues.present(profile?.targetWeightKg) ?? current ?? 70
        if let weekly = profile?.weeklyTargetKg, weekly != 0 { form.weeklyKg = abs(weekly) }
        if let day = profile?.targetDay, day > today {
            form.targetDate = day
            if profile?.weeklyTargetKg == nil { form.paceMode = .date }
        }
        self.form = form
        original = form
    }

    /// Reprend les réglages enregistrés (pas, mode calories).
    public func load(using reader: CachingReader) async {
        settings.startLoading()
        settings = await reader.load(Endpoints.settings(), previous: settings)
        if let value = settings.value, form == original {
            if let steps = value.stepGoal { form.stepGoal = Int(steps.rounded()) }
            form.suggestedMacros = value.goalPlan?.macroMode == EnergyPlan.suggestedMacros
            if value.autoKcalGoal == false {
                form.calorieMode = .manual
                if let kcal = value.kcalInGoal { form.manualKcalIn = kcal }
            }
            original = form
            neverPlanned = Self.isUntouched(value)
            if neverPlanned {
                // Le vrai plan est proposé tout de suite : il reste à l'enregistrer.
                form.calorieMode = .auto
                form.suggestedMacros = true
            }
        }
    }

    /// L'apport d'usine et pas une macro : personne n'a choisi ça, l'ancienne inscription l'a laissé.
    static func isUntouched(_ settings: UserSettings) -> Bool {
        settings.autoKcalGoal == false && settings.kcalInGoal == 3_200
            && [settings.proteinGoal, settings.carbsGoal, settings.fatGoal].allSatisfy { ($0 ?? 0) == 0 }
    }

    public func loadHistory(using reader: CachingReader) async {
        history.startLoading()
        history = await reader.load(Endpoints.goalHistory(), previous: history)
    }

    // MARK: Brouillon

    public var hasChanges: Bool { form != original }

    /// Le brouillon envoyé au serveur : le cap complet, et du corps seulement ce qui a changé.
    public var draft: GoalPlanDraft { draft(for: form) }

    /// Le même brouillon à un autre rythme, pour comparer les cartes.
    public func draft(weekly: Double) -> GoalPlanDraft? {
        guard form.goalType != .maintain, issues[.targetWeightKg] == nil, issues[.goalType] == nil else { return nil }
        var other = form
        other.paceMode = .weekly
        other.weeklyKg = weekly
        // Les cartes disent l'apport calculé, même quand la personne fixe le sien.
        other.calorieMode = .auto
        return draft(for: other)
    }

    private func draft(for f: Form) -> GoalPlanDraft {
        var draft = GoalPlanDraft(goalType: f.goalType, stepGoal: f.stepGoal, calorieMode: f.calorieMode)
        if f.goalType != .maintain {
            draft.targetWeightKg = f.targetWeightKg
            switch f.paceMode {
            case .weekly: draft.pace = .init(mode: .weekly, weeklyKg: f.weeklyKg)
            case .date: draft.pace = f.targetDate.map { .init(mode: .date, targetDate: $0) }
            }
        }
        if f.calorieMode == .manual { draft.manualKcalIn = f.manualKcalIn }
        if f.suggestedMacros != original.suggestedMacros {
            draft.energyPlan = EnergyPlan(macroMode: f.suggestedMacros ? EnergyPlan.suggestedMacros : EnergyPlan.percentMacros)
        }
        var body = GoalPlanDraft.Body()
        if f.sex != original.sex { body.sex = f.sex }
        if f.birthDate != original.birthDate { body.birthDate = f.birthDate }
        if f.heightCm != original.heightCm { body.heightCm = f.heightCm }
        if !weightFollowsJournal, f.currentWeightKg != original.currentWeightKg { body.currentWeightKg = f.currentWeightKg }
        if f.activityLevel != original.activityLevel { body.activityLevel = f.activityLevel }
        if f.sessionsPerWeek != original.sessionsPerWeek { body.trainingDaysPerWeek = f.sessionsPerWeek }
        if body != GoalPlanDraft.Body() { draft.body = body }
        return draft
    }

    /// Le poids le plus bas qu'on accepte de viser pour sa taille.
    public var minimumTargetKg: Double? { PlanRules.minimumTargetKg(heightCm: form.heightCm) }

    /// Le rythme le plus rapide accepté pour ce cap et ce poids.
    public var maximumWeeklyKg: Double { PlanRules.maximumWeeklyKg(goal: form.goalType, currentKg: form.currentWeightKg) }

    /// Le jour d'arrivée le plus proche possible.
    public var earliestTargetDay: DayKey? {
        PlanRules.earliestTargetDay(goal: form.goalType, targetKg: form.targetWeightKg, currentKg: form.currentWeightKg, today: today)
    }

    /// Vrai quand l'apport fixé à la main passe sous le plancher de la personne.
    public var isManualTooLow: Bool {
        guard form.calorieMode == .manual, let minimum = minimumManualKcal else { return false }
        return form.manualKcalIn < minimum
    }

    public var issues: [Field: Issue] {
        var issues: [Field: Issue] = [:]
        let f = form
        if f.goalType != .maintain {
            if f.goalType == .lose, PlanRules.isMinor(birthDate: f.birthDate, today: today) { issues[.goalType] = .tooYoungToLose }
            switch PlanRules.targetProblem(goal: f.goalType, targetKg: f.targetWeightKg, currentKg: f.currentWeightKg, heightCm: f.heightCm) {
            case .outOfRange: issues[.targetWeightKg] = .outOfRange
            case .wrongSide: issues[.targetWeightKg] = .targetWrongSide
            case .tooLow: issues[.targetWeightKg] = .targetTooLow
            case nil: break
            }
            switch f.paceMode {
            case .weekly:
                if f.weeklyKg < 0.05 {
                    issues[.weeklyKg] = .outOfRange
                } else if f.weeklyKg > maximumWeeklyKg {
                    issues[.weeklyKg] = .tooFast
                }
            case .date:
                if let date = f.targetDate {
                    if date <= today {
                        issues[.targetDate] = .dateInPast
                    } else if issues[.targetWeightKg] == nil, let earliest = earliestTargetDay, date < earliest {
                        issues[.targetDate] = .dateTooSoon
                    }
                } else {
                    issues[.targetDate] = .outOfRange
                }
            }
        }
        if !Self.stepRange.contains(f.stepGoal) { issues[.stepGoal] = .outOfRange }
        if f.calorieMode == .manual, !Self.kcalRange.contains(f.manualKcalIn) { issues[.manualKcalIn] = .outOfRange }
        return issues
    }

    /// Ajuste la cible quand le cap change de sens.
    public func goalTypeChanged() {
        guard let current = currentWeightKg else { return }
        switch form.goalType {
        case .lose where form.targetWeightKg >= current, .gain where form.targetWeightKg <= current:
            form.targetWeightKg = PlanRules.startingTargetKg(goal: form.goalType, currentKg: current, heightCm: form.heightCm)
        case .maintain: form.targetWeightKg = current
        default: break
        }
    }

    // MARK: Aperçu et enregistrement

    /// Demande au serveur le plan correspondant au brouillon (rien n'est enregistré).
    public func refreshPreview(using reader: CachingReader) async {
        guard issues.isEmpty else {
            preview = .idle
            return
        }
        preview = .loading
        let draft = self.draft
        do {
            let result: GoalPlanPreview = try await reader.fetchLive(Endpoints.goalPlanPreview(draft))
            guard !Task.isCancelled, draft == self.draft else { return }
            preview = .loaded(result)
            minimumManualKcal = result.minimumManualKcal ?? minimumManualKcal
        } catch {
            // Une réponse pour un brouillon dépassé ne doit pas effacer l'aperçu du brouillon courant.
            guard !Task.isCancelled, draft == self.draft else { return }
            let apiError = error.settingsAPIError
            preview = apiError.kind == .transport ? .offline : .failed(apiError)
        }
    }

    public var canSave: Bool {
        guard !isSaving, issues.isEmpty, case .loaded(let result) = preview else { return false }
        return result.canSave
    }

    /// Enregistre le plan (profil et réglages ensemble, sûr à rejouer). En ligne.
    @discardableResult
    public func save(using reader: CachingReader) async -> Bool {
        guard canSave else { return false }
        isSaving = true
        saveErrors = ServerFormErrors()
        defer { isSaving = false }
        do {
            let result: GoalPlanSaveResult = try await reader.fetchLive(Endpoints.saveGoalPlan(draft))
            lastSaved = result
            original = form
            neverPlanned = false
            return true
        } catch {
            saveErrors = ServerFormErrors(error.settingsAPIError)
            return false
        }
    }

    /// Essai à blanc : ce que le plan changerait pour suivre la dernière pesée.
    public func checkRefresh(using reader: CachingReader) async {
        refresh = .checking
        do {
            let result: GoalPlanRefreshResult = try await reader.fetchLive(Endpoints.refreshGoalPlan(dryRun: true))
            refresh = .proposal(result)
        } catch {
            refresh = .failed(error.settingsAPIError)
        }
    }

    /// Applique le rafraîchissement proposé.
    public func applyRefresh(using reader: CachingReader) async {
        refresh = .applying
        do {
            let result: GoalPlanRefreshResult = try await reader.fetchLive(Endpoints.refreshGoalPlan())
            refresh = .applied(result)
        } catch {
            refresh = .failed(error.settingsAPIError)
        }
    }

    public func dismissRefresh() { refresh = .idle }
}
