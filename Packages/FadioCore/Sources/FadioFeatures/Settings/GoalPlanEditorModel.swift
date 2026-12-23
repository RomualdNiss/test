import Foundation
import Observation

/// L'objectif et le plan : le cap (perdre, maintenir, prendre), le rythme, les pas, les calories.
/// Chaque réglage est montré tel que le serveur le calcule (`/goal-plan/preview`, en ligne) ; rien n'est recalculé ici.
/// Le corps vient du profil enregistré (il s'édite dans l'écran Profil).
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

        public init() {}
    }

    public enum Field: String, Sendable { case targetWeightKg, weeklyKg, targetDate, stepGoal, manualKcalIn }

    public enum Issue: String, Equatable, Sendable {
        /// Perdre vers un poids plus haut, ou prendre vers un poids plus bas.
        case targetWrongSide
        case outOfRange
        case dateInPast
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

    public static let paceOptions: [Double] = [0.25, 0.5, 0.75, 1.0]

    /// Les rythmes proposés, avec celui déjà choisi ailleurs (0,3 kg sur le site) : sans lui, la ligne restait vide.
    public static func paceOptions(including current: Double) -> [Double] {
        paceOptions.contains(current) ? paceOptions : (paceOptions + [current]).sorted()
    }

    public static let weightRange: ClosedRange<Double> = 30...300
    public static let stepRange: ClosedRange<Int> = 0...50_000
    public static let kcalRange: ClosedRange<Double> = 1000...6000

    public var form = Form()
    public private(set) var original = Form()
    /// Le poids actuel connu (profil), pour vérifier le sens de l'objectif.
    public private(set) var currentWeightKg: Double?
    public private(set) var settings: Loadable<UserSettings> = .idle
    public private(set) var history: Loadable<GoalHistory> = .idle
    public private(set) var preview: PreviewState = .idle
    public private(set) var refresh: RefreshState = .idle
    public private(set) var isSaving = false
    public private(set) var saveErrors = ServerFormErrors()
    public private(set) var lastSaved: GoalPlanSaveResult?
    private let today: DayKey

    public init(profile: UserProfile?, today: DayKey) {
        self.today = today
        var form = Form()
        // Un poids à 0 en base n'est pas un poids (il fausserait « cible du mauvais côté »).
        let current = MeasuredValues.present(profile?.currentWeightKg)
        currentWeightKg = current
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
            if value.autoKcalGoal == false {
                form.calorieMode = .manual
                if let kcal = value.kcalInGoal { form.manualKcalIn = kcal }
            }
            original = form
        }
    }

    public func loadHistory(using reader: CachingReader) async {
        history.startLoading()
        history = await reader.load(Endpoints.goalHistory(), previous: history)
    }

    // MARK: Brouillon

    public var hasChanges: Bool { form != original }

    /// Le brouillon envoyé au serveur : le cap complet ; le corps est pris dans le profil enregistré.
    public var draft: GoalPlanDraft {
        let f = form
        var draft = GoalPlanDraft(goalType: f.goalType, stepGoal: f.stepGoal, calorieMode: f.calorieMode)
        if f.goalType != .maintain {
            draft.targetWeightKg = f.targetWeightKg
            switch f.paceMode {
            case .weekly: draft.pace = .init(mode: .weekly, weeklyKg: f.weeklyKg)
            case .date: draft.pace = f.targetDate.map { .init(mode: .date, targetDate: $0) }
            }
        }
        if f.calorieMode == .manual { draft.manualKcalIn = f.manualKcalIn }
        return draft
    }

    public var issues: [Field: Issue] {
        var issues: [Field: Issue] = [:]
        let f = form
        if f.goalType != .maintain {
            if !Self.weightRange.contains(f.targetWeightKg) {
                issues[.targetWeightKg] = .outOfRange
            } else if let current = currentWeightKg {
                if f.goalType == .lose, f.targetWeightKg >= current { issues[.targetWeightKg] = .targetWrongSide }
                if f.goalType == .gain, f.targetWeightKg <= current { issues[.targetWeightKg] = .targetWrongSide }
            }
            switch f.paceMode {
            case .weekly:
                if !(0.1...1.5).contains(f.weeklyKg) { issues[.weeklyKg] = .outOfRange }
            case .date:
                if let date = f.targetDate {
                    if date <= today { issues[.targetDate] = .dateInPast }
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
        case .lose where form.targetWeightKg >= current: form.targetWeightKg = max(Self.weightRange.lowerBound, current - 5)
        case .gain where form.targetWeightKg <= current: form.targetWeightKg = min(Self.weightRange.upperBound, current + 5)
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
