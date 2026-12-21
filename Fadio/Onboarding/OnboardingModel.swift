import Foundation
import Observation
import FadioCore

/// L'onboarding : le corps, puis le cap. Le plan est calculé par le serveur à chaque réglage.
@MainActor
@Observable
final class OnboardingModel {
    /// Trois écrans d'accueil (mascotte), le corps, le cap, puis « Ton plan est prêt ».
    enum Step: Int, CaseIterable {
        case welcome, logging, friends, body, goal, done

        var isIntro: Bool { self == .welcome || self == .logging || self == .friends }
    }

    enum PreviewState: Equatable {
        case idle
        case loading
        case loaded(GoalPlanPreview)
        case failed(String)
    }

    var step: Step = .welcome

    /// Rang de l'étape (1…n) pour la barre de progression et VoiceOver.
    var stepNumber: Int { step.rawValue + 1 }
    static var stepCount: Int { Step.allCases.count }

    /// Étape suivante (sans enregistrer : le cap s'enregistre par `save`).
    func advance() {
        guard step != .goal, step != .done, let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    func back() {
        guard step != .welcome, step != .done, let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    /// « Passer » l'accueil : directement aux questions.
    func skipIntro() {
        if step.isIntro { step = .body }
    }

    /// Le plan calculé par le serveur, pour l'écran de fin.
    var savedPreview: GoalPlanPreview? {
        if case .loaded(let result) = preview { return result }
        return nil
    }

    // Le corps
    var sex: Sex?
    var birthDate = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    var heightCm: Double = 170
    var weightKg: Double = 70
    var activity: ActivityLevel = .light
    var trainingDaysPerWeek = 3

    // Le cap
    var goalType: GoalType = .maintain
    var targetWeightKg: Double = 70
    var weeklyKg: Double = 0.5
    var stepGoal = 8000

    private(set) var preview: PreviewState = .idle
    private(set) var isSaving = false
    var saveError: String?

    static let paceOptions: [Double] = [0.25, 0.5, 0.75, 1.0]
    static let heightRange: ClosedRange<Double> = 120...230
    static let weightRange: ClosedRange<Double> = 30...300

    var birthDateRange: ClosedRange<Date> {
        let calendar = Calendar.current
        return (calendar.date(byAdding: .year, value: -100, to: .now) ?? .distantPast)...(calendar.date(byAdding: .year, value: -13, to: .now) ?? .now)
    }

    var bodyIsComplete: Bool { sex != nil }

    /// Reprend ce que le profil sait déjà, pour ne rien redemander.
    func prefill(from profile: UserProfile?) {
        guard let profile else { return }
        sex = profile.sexValue == .unknown ? nil : profile.sexValue
        if let day = profile.birthDay, let date = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) {
            birthDate = date
        }
        if let height = profile.heightCm { heightCm = height }
        // Un poids à 0 en base n'est pas un poids : on garde la valeur par défaut du formulaire.
        if let weight = profile.currentWeightKg, weight > 0 { weightKg = weight }
        if let level = profile.activityLevelValue { activity = level }
        if let days = profile.trainingDaysPerWeek { trainingDaysPerWeek = days }
        if let goal = profile.goalTypeValue { goalType = goal }
        targetWeightKg = profile.targetWeightKg.flatMap { $0 > 0 ? $0 : nil } ?? weightKg
        if let weekly = profile.weeklyTargetKg, weekly != 0 { weeklyKg = abs(weekly) }
    }

    var birthDay: DayKey {
        DayKey(date: birthDate, timeZone: .current)
    }

    var profilePatch: ProfilePatch {
        ProfilePatch(sex: sex, birthDate: birthDay, heightCm: heightCm.rounded(), currentWeightKg: weightKg,
                     goalType: goalType, activityLevel: activity, trainingDaysPerWeek: trainingDaysPerWeek,
                     timezone: TimeZone.current.identifier, language: Locale.current.language.languageCode?.identifier)
    }

    var draft: GoalPlanDraft {
        GoalPlanDraft(
            goalType: goalType,
            targetWeightKg: goalType == .maintain ? nil : targetWeightKg,
            body: .init(sex: sex, birthDate: birthDay, heightCm: heightCm.rounded(), currentWeightKg: weightKg,
                        activityLevel: activity, trainingDaysPerWeek: trainingDaysPerWeek),
            pace: goalType == .maintain ? nil : .init(mode: .weekly, weeklyKg: weeklyKg),
            stepGoal: stepGoal
        )
    }

    func goalChanged() {
        switch goalType {
        case .lose: targetWeightKg = min(targetWeightKg, weightKg - 1)
        case .gain: targetWeightKg = max(targetWeightKg, weightKg + 1)
        case .maintain: targetWeightKg = weightKg
        }
    }

    /// Demande le plan au serveur (rien n'est enregistré).
    func refreshPreview(api: APIClient) async {
        preview = .loading
        do {
            let result: GoalPlanPreview = try await api.send(Endpoints.goalPlanPreview(draft))
            guard !Task.isCancelled else { return }
            preview = .loaded(result)
        } catch {
            guard !Task.isCancelled else { return }
            preview = .failed(error.userMessage)
        }
    }

    var canSave: Bool {
        if case .loaded(let result) = preview { return result.canSave && !isSaving }
        return false
    }

    /// Termine l'onboarding (profil), puis enregistre le plan. Les deux sont sûrs à rejouer.
    func save(api: APIClient) async -> Bool {
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            _ = try await api.send(Endpoints.completeOnboarding(profilePatch))
            _ = try await api.send(Endpoints.saveGoalPlan(draft))
            step = .done
            return true
        } catch {
            saveError = error.userMessage
            return false
        }
    }
}
